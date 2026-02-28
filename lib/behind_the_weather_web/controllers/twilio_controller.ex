defmodule BehindTheWeatherWeb.TwilioController do
  use BehindTheWeatherWeb, :controller

  require Logger

  alias BehindTheWeather.Geocoder
  alias BehindTheWeather.Weather
  alias BehindTheWeather.Script
  alias BehindTheWeather.Voice
  alias BehindTheWeather.AudioStore
  alias BehindTheWeather.PendingForecasts

  def voice(conn, _params) do
    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Matthew">Welcome to Behind the Weather. Enter your 5-digit zip code, followed by the pound sign.</Say>
      <Gather numDigits="5" action="/webhooks/twilio/gather" method="POST"/>
      <Say>We didn't receive any input. Goodbye.</Say>
      <Hangup/>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  def gather(conn, %{"Digits" => digits, "CallSid" => call_sid}) do
    case Geocoder.lookup(digits) do
      {:ok, location} ->
        host = BehindTheWeatherWeb.Endpoint.url()

        Task.start(fn -> generate_and_redirect(call_sid, location, host) end)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Say voice="Polly.Matthew">Stand by. Your forecast is being prepared.</Say>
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
          <Say voice="Polly.Matthew">We couldn't find that zip code. Please try again.</Say>
          <Redirect method="POST">/webhooks/twilio/voice</Redirect>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)
    end
  end

  def gather(conn, _params) do
    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Matthew">Something went wrong. Please try again.</Say>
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
      {:ok, audio_id} ->
        PendingForecasts.delete(call_sid)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/#{audio_id}</Play>
          <Pause length="1"/>
          <Say voice="Polly.Matthew">This has been Behind the Weather. Stay dry out there.</Say>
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
          <Say voice="Polly.Matthew">We're sorry, something went wrong preparing your forecast. Please try again later.</Say>
          <Hangup/>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)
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
        Logger.warning("Forecast generation failed for #{location.city}, #{location.state}: #{inspect(reason)}")
        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    end
  end

  defp redirect_call(call_sid, url) do
    account_sid = Application.get_env(:behind_the_weather, :twilio_account_sid)
    auth_token = Application.get_env(:behind_the_weather, :twilio_auth_token)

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
