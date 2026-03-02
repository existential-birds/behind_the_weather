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
  alias BehindTheWeather.ForecastCache

  def voice(conn, _params) do
    host = BehindTheWeatherWeb.Endpoint.url()
    audio = canned_audio_base(host)

    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{audio}/welcome.mp3</Play>
      <Gather input="dtmf speech" numDigits="5" speechTimeout="auto" language="en-US" action="/webhooks/twilio/gather" method="POST"/>
      <Play>#{audio}/no_input.mp3</Play>
      <Hangup/>
    </Response>
    """

    send_twiml(conn, twiml)
  end

  def gather(conn, %{"SpeechResult" => speech_text, "CallSid" => call_sid}) do
    host = BehindTheWeatherWeb.Endpoint.url()
    PendingForecasts.store_pending(call_sid)

    # Respond immediately with hold music, resolve location in background.
    # LLM resolution can take 10-15s which exceeds Twilio's webhook timeout.
    Task.Supervisor.start_child(BehindTheWeather.TaskSupervisor, fn ->
      try do
        resolve_and_generate(call_sid, speech_text, host)
      rescue
        e ->
          Logger.error("Background speech task crashed for call #{call_sid}: #{Exception.message(e)}\n#{Exception.format_stacktrace(__STACKTRACE__)}")
          PendingForecasts.store_failed(call_sid)
          redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
      end
    end)

    send_twiml(conn, hold_music_twiml(host))
  end

  def gather(conn, %{"Digits" => digits, "CallSid" => call_sid})
      when byte_size(digits) == 5 do
    host = BehindTheWeatherWeb.Endpoint.url()

    case Geocoder.lookup(digits) do
      {:ok, location} ->
        PendingForecasts.store_pending(call_sid)

        Task.Supervisor.start_child(BehindTheWeather.TaskSupervisor, fn ->
          try do
            generate_and_redirect(call_sid, location, host)
          rescue
            e ->
              Logger.error("Background forecast task crashed for call #{call_sid}: #{Exception.message(e)}\n#{Exception.format_stacktrace(__STACKTRACE__)}")
              PendingForecasts.store_failed(call_sid)
              redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
          end
        end)

        send_twiml(conn, hold_music_twiml(host))

      {:error, :not_found} ->
        audio = canned_audio_base(host)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{audio}/invalid_zip.mp3</Play>
          <Redirect method="POST">/webhooks/twilio/voice</Redirect>
        </Response>
        """

        send_twiml(conn, twiml)
    end
  end

  def gather(conn, _params) do
    host = BehindTheWeatherWeb.Endpoint.url()
    audio = canned_audio_base(host)

    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{audio}/generic_error.mp3</Play>
      <Redirect method="POST">/webhooks/twilio/voice</Redirect>
    </Response>
    """

    send_twiml(conn, twiml)
  end

  def forecast(conn, %{"CallSid" => call_sid}) do
    host = BehindTheWeatherWeb.Endpoint.url()

    case PendingForecasts.lookup(call_sid) do
      {:ok, audio_id} when is_binary(audio_id) ->
        # Don't delete — the TwiML <Redirect> and Twilio API redirect can both
        # fire, causing duplicate requests. Letting the entry expire naturally
        # means the second request also finds the audio instead of getting :error.

        unless Regex.match?(~r/^[A-Za-z0-9_-]+$/, audio_id) do
          raise "Invalid audio_id: #{inspect(audio_id)}"
        end

        audio = canned_audio_base(host)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/#{audio_id}</Play>
          <Pause length="1"/>
          <Play>#{audio}/goodbye.mp3</Play>
          <Hangup/>
        </Response>
        """

        send_twiml(conn, twiml)

      {:ok, :pending} ->
        # Still processing — loop back to hold music (skip standby/intro)
        audio = canned_audio_base(host)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play loop="3">#{audio}/polycom_hold.mp3</Play>
          <Redirect method="POST">/webhooks/twilio/forecast</Redirect>
        </Response>
        """

        send_twiml(conn, twiml)

      {:ok, :failed} ->
        Logger.error("Serving forecast_error.mp3 for call #{call_sid}: forecast pipeline failed")
        PendingForecasts.delete(call_sid)
        audio = canned_audio_base(host)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{audio}/forecast_error.mp3</Play>
          <Hangup/>
        </Response>
        """

        send_twiml(conn, twiml)

      :error ->
        Logger.error("Serving forecast_error.mp3 for call #{call_sid}: no pending forecast found (expired or never created)")
        audio = canned_audio_base(host)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{audio}/forecast_error.mp3</Play>
          <Hangup/>
        </Response>
        """

        send_twiml(conn, twiml)
    end
  end

  defp send_twiml(conn, twiml) do
    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  defp hold_music_twiml(host) do
    audio = canned_audio_base(host)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Play>#{audio}/standby.mp3</Play>
      <Play>#{audio}/intro_music.mp3</Play>
      <Play loop="3">#{audio}/polycom_hold.mp3</Play>
      <Redirect method="POST">/webhooks/twilio/forecast</Redirect>
    </Response>
    """
  end

  defp canned_audio_base(host) do
    "#{host}/audio/#{Voice.provider_dir()}"
  end

  defp resolve_and_generate(call_sid, speech_text, host) do
    case LocationResolver.resolve_speech(speech_text) do
      {:ok, location} ->
        generate_and_redirect(call_sid, location, host)

      {:error, reason} ->
        Logger.warning("Speech resolution failed for \"#{speech_text}\": #{inspect(reason)}")
        PendingForecasts.store_failed(call_sid)
        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    end
  end

  defp generate_and_redirect(call_sid, location, host) do
    Logger.info("generate_and_redirect: starting for #{location.city}, #{location.state}")

    audio_data =
      case ForecastCache.get(location.lat, location.lon) do
        {:ok, cached_audio} ->
          Logger.info("Forecast cache hit for #{location.city}, #{location.state}")
          {:ok, cached_audio}

        :miss ->
          Logger.info("Forecast cache miss, generating fresh forecast")

          with {:ok, weather} <- Weather.fetch(location.lat, location.lon),
               {:ok, script_text} <- Script.generate(location, weather) do
            Logger.info("Script generated (#{byte_size(script_text)} bytes), synthesizing voice")

            case Voice.synthesize(script_text) do
              {:ok, audio} ->
                Logger.info("Voice synthesis success (#{byte_size(audio)} bytes)")
                ForecastCache.put(location.lat, location.lon, audio)
                {:ok, audio}

              {:error, reason} = error ->
                Logger.error("Voice synthesis failed: #{inspect(reason)}")
                error
            end
          else
            {:error, reason} = error ->
              Logger.error(
                "Pipeline failed before voice synthesis: #{inspect(reason)}"
              )

              error
          end
      end

    case audio_data do
      {:ok, audio} ->
        {:ok, audio_id} = AudioStore.store(audio)
        Logger.info("Forecast stored as #{audio_id}, redirecting call #{call_sid}")
        PendingForecasts.store(call_sid, audio_id)
        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")

      {:error, reason} ->
        Logger.error(
          "Forecast generation failed for #{location.city}, #{location.state}: #{inspect(reason)}"
        )

        PendingForecasts.store_failed(call_sid)
        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    end
  end

  defp twilio_api_base,
    do:
      Application.get_env(
        :behind_the_weather,
        :twilio_api_base_url,
        "https://api.twilio.com"
      )

  defp redirect_call(call_sid, url) do
    account_sid = Application.fetch_env!(:behind_the_weather, :twilio_account_sid)
    auth_token = Application.fetch_env!(:behind_the_weather, :twilio_auth_token)

    api_url = "#{twilio_api_base()}/2010-04-01/Accounts/#{account_sid}/Calls/#{call_sid}.json"

    case Req.post(api_url, form: [Url: url, Method: "POST"], auth: {:basic, "#{account_sid}:#{auth_token}"}) do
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
