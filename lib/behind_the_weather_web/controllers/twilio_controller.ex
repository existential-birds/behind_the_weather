defmodule BehindTheWeatherWeb.TwilioController do
  use BehindTheWeatherWeb, :controller

  require Logger

  alias BehindTheWeather.Geocoder
  alias BehindTheWeather.Weather
  alias BehindTheWeather.Script
  alias BehindTheWeather.Voice
  alias BehindTheWeather.AudioStore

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

  def gather(conn, %{"Digits" => digits}) do
    case Geocoder.lookup(digits) do
      {:ok, location} ->
        handle_forecast(conn, location)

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

  defp handle_forecast(conn, location) do
    with {:ok, weather} <- Weather.fetch(location.lat, location.lon),
         {:ok, script_text} <- Script.generate(location, weather),
         {:ok, audio_data} <- Voice.synthesize(script_text),
         {:ok, audio_id} <- AudioStore.store(audio_data) do
      host = BehindTheWeatherWeb.Endpoint.url()

      twiml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <Response>
        <Say voice="Polly.Matthew">Stand by. Your forecast is being prepared.</Say>
        <Pause length="1"/>
        <Play>#{host}/audio/#{audio_id}</Play>
        <Say voice="Polly.Matthew">This has been Behind the Weather. Stay dry out there.</Say>
        <Hangup/>
      </Response>
      """

      conn
      |> put_resp_content_type("application/xml")
      |> send_resp(200, twiml)
    else
      {:error, reason} ->
        Logger.warning("Forecast generation failed for #{location.city}, #{location.state}: #{inspect(reason)}")
        fallback_twiml(conn, location)
    end
  end

  defp fallback_twiml(conn, location) do
    city = escape_xml(location.city)
    state = escape_xml(location.state)

    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Matthew">We're sorry, we couldn't generate your dramatic forecast for #{city}, #{state} right now. Please try again later.</Say>
      <Hangup/>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  defp escape_xml(value) when is_binary(value) do
    value
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end
end
