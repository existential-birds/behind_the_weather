defmodule BehindTheWeatherWeb.TwilioController do
  use BehindTheWeatherWeb, :controller

  require Logger

  alias BehindTheWeather.Geocoder
  alias BehindTheWeather.Weather
  alias BehindTheWeather.Script
  alias BehindTheWeather.Voice
  alias BehindTheWeather.AudioStore
  alias BehindTheWeather.PendingForecasts
  alias BehindTheWeather.LocationResolver

  def voice(conn, _params) do
    host = BehindTheWeatherWeb.Endpoint.url()

    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{host}/audio/welcome.mp3</Play>
      <Gather input="dtmf speech" numDigits="5" speechTimeout="auto" language="en-US" action="/webhooks/twilio/gather" method="POST"/>
      <Play>#{host}/audio/no_input.mp3</Play>
      <Hangup/>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  def gather(conn, %{"SpeechResult" => speech_text, "CallSid" => call_sid}) do
    host = BehindTheWeatherWeb.Endpoint.url()

    # Respond immediately with hold music, resolve location in background.
    # LLM resolution can take 10-15s which exceeds Twilio's webhook timeout.
    Task.Supervisor.start_child(BehindTheWeather.TaskSupervisor, fn ->
      resolve_and_generate(call_sid, speech_text, host)
    end)

    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{host}/audio/standby.mp3</Play>
      <Play>#{host}/audio/intro_music.mp3</Play>
      <Play loop="0">#{host}/audio/polycom_hold.mp3</Play>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  def gather(conn, %{"Digits" => digits, "CallSid" => call_sid})
      when byte_size(digits) == 5 do
    host = BehindTheWeatherWeb.Endpoint.url()

    case Geocoder.lookup(digits) do
      {:ok, location} ->
        Task.Supervisor.start_child(BehindTheWeather.TaskSupervisor, fn ->
          generate_and_redirect(call_sid, location, host)
        end)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/standby.mp3</Play>
          <Play>#{host}/audio/intro_music.mp3</Play>
          <Play loop="0">#{host}/audio/polycom_hold.mp3</Play>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)

      {:error, :not_found} ->
        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/invalid_zip.mp3</Play>
          <Redirect method="POST">/webhooks/twilio/voice</Redirect>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)
    end
  end

  def gather(conn, _params) do
    host = BehindTheWeatherWeb.Endpoint.url()

    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{host}/audio/generic_error.mp3</Play>
      <Redirect method="POST">/webhooks/twilio/voice</Redirect>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  def forecast(conn, %{"CallSid" => call_sid}) do
    host = BehindTheWeatherWeb.Endpoint.url()

    case PendingForecasts.lookup(call_sid) do
      {:ok, audio_id} when is_binary(audio_id) ->
        PendingForecasts.delete(call_sid)

        unless Regex.match?(~r/^[A-Za-z0-9_-]+$/, audio_id) do
          raise "Invalid audio_id: #{inspect(audio_id)}"
        end

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/#{audio_id}</Play>
          <Pause length="1"/>
          <Play>#{host}/audio/goodbye.mp3</Play>
          <Hangup/>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)

      :error ->
        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/forecast_error.mp3</Play>
          <Hangup/>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)
    end
  end

  defp resolve_and_generate(call_sid, speech_text, host) do
    case LocationResolver.resolve_speech(speech_text) do
      {:ok, location} ->
        generate_and_redirect(call_sid, location, host)

      {:error, reason} ->
        Logger.warning("Speech resolution failed for \"#{speech_text}\": #{inspect(reason)}")
        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    end
  end

  defp generate_and_redirect(call_sid, location, host) do
    with {:ok, weather} <- Weather.fetch(location.lat, location.lon),
         {:ok, script_text} <- Script.generate(location, weather),
         {:ok, audio_data} <- Voice.synthesize(script_text),
         {:ok, audio_id} <- AudioStore.store(audio_data) do
      PendingForecasts.store(call_sid, audio_id)
      redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    else
      {:error, reason} ->
        Logger.warning(
          "Forecast generation failed for #{location.city}, #{location.state}: #{inspect(reason)}"
        )

        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    end
  end

  defp redirect_call(call_sid, url) do
    account_sid = Application.fetch_env!(:behind_the_weather, :twilio_account_sid)
    auth_token = Application.fetch_env!(:behind_the_weather, :twilio_auth_token)

    api_url = "https://api.twilio.com/2010-04-01/Accounts/#{account_sid}/Calls/#{call_sid}.json"

    case Req.post(api_url, form: [Url: url, Method: "POST"], auth: {account_sid, auth_token}) do
      {:ok, %{status: status}} when status in 200..299 ->
        :ok

      {:ok, %{status: status, body: body}} ->
        Logger.warning("Twilio call redirect failed (#{status}): #{inspect(body)}")
        {:error, :redirect_failed}

      {:error, reason} ->
        Logger.warning("Twilio call redirect error: #{inspect(reason)}")
        {:error, reason}
    end
  end
end
