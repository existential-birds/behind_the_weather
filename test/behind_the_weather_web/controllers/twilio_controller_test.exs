defmodule BehindTheWeatherWeb.TwilioControllerTest do
  use BehindTheWeatherWeb.ConnCase

  alias BehindTheWeather.PendingForecasts

  describe "POST /webhooks/twilio/voice" do
    test "returns TwiML with Gather for zip code input (speech and dtmf)", %{conn: conn} do
      conn = conn |> sign_twilio("/webhooks/twilio/voice") |> post("/webhooks/twilio/voice")
      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "<Gather"
      assert body =~ ~s(input="dtmf speech")
      assert body =~ ~s(numDigits="5")
      assert body =~ ~s(speechTimeout="auto")
      assert body =~ "welcome.mp3"
    end
  end

  describe "POST /webhooks/twilio/gather" do
    test "returns error TwiML for invalid zip code", %{conn: conn} do
      params = %{"Digits" => "00000", "CallSid" => "CA123"}

      conn =
        conn
        |> sign_twilio("/webhooks/twilio/gather", params)
        |> post("/webhooks/twilio/gather", params)

      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "invalid_zip.mp3"
      assert body =~ "<Redirect"
    end

    test "returns hold music TwiML for valid zip code", %{conn: conn} do
      params = %{"Digits" => "10001", "CallSid" => "CA456"}

      conn =
        conn
        |> sign_twilio("/webhooks/twilio/gather", params)
        |> post("/webhooks/twilio/gather", params)

      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "<Play"
      assert body =~ ~s(loop="3")
      assert body =~ "<Redirect"
      assert body =~ "intro_music.mp3"
      assert body =~ "polycom_hold.mp3"
      assert body =~ "standby.mp3"
    end

    test "returns error TwiML when no digits provided", %{conn: conn} do
      conn = conn |> sign_twilio("/webhooks/twilio/gather") |> post("/webhooks/twilio/gather")
      body = response(conn, 200)
      assert body =~ "generic_error.mp3"
      assert body =~ "<Redirect"
    end

    test "returns hold music TwiML for valid spoken zip code", %{conn: conn} do
      params = %{"SpeechResult" => "10001", "CallSid" => "CA_SPEECH1"}

      conn =
        conn
        |> sign_twilio("/webhooks/twilio/gather", params)
        |> post("/webhooks/twilio/gather", params)

      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "standby.mp3"
      assert body =~ "intro_music.mp3"
      assert body =~ "polycom_hold.mp3"
    end

    test "returns hold music TwiML for any speech input", %{conn: conn} do
      params = %{"SpeechResult" => "asdfghjkl", "CallSid" => "CA_SPEECH2"}

      conn =
        conn
        |> sign_twilio("/webhooks/twilio/gather", params)
        |> post("/webhooks/twilio/gather", params)

      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "standby.mp3"
      assert body =~ "intro_music.mp3"
      assert body =~ "polycom_hold.mp3"
    end
  end

  describe "POST /webhooks/twilio/forecast" do
    test "plays forecast audio when pending forecast exists", %{conn: conn} do
      call_sid = "CA789"
      audio_id = "test-audio-id"
      PendingForecasts.store(call_sid, audio_id)

      params = %{"CallSid" => call_sid}

      conn =
        conn
        |> sign_twilio("/webhooks/twilio/forecast", params)
        |> post("/webhooks/twilio/forecast", params)

      body = response(conn, 200)
      assert body =~ "<Play>"
      assert body =~ audio_id
      assert body =~ "goodbye.mp3"
      assert body =~ "<Hangup/>"

      # Entry is kept (not deleted) to handle duplicate Twilio requests
      assert PendingForecasts.lookup(call_sid) == {:ok, audio_id}
    end

    test "returns error TwiML when no pending forecast", %{conn: conn} do
      params = %{"CallSid" => "CA_UNKNOWN"}

      conn =
        conn
        |> sign_twilio("/webhooks/twilio/forecast", params)
        |> post("/webhooks/twilio/forecast", params)

      body = response(conn, 200)
      assert body =~ "forecast_error.mp3"
      assert body =~ "<Hangup/>"
    end
  end

  describe "GET /audio/:id" do
    test "returns stored audio file", %{conn: conn} do
      {:ok, id} = BehindTheWeather.AudioStore.store(<<0xFF, 0xFB, 0x90>>)
      conn = get(conn, "/audio/#{id}")
      assert response(conn, 200)
    end

    test "returns 404 for unknown id", %{conn: conn} do
      conn = get(conn, "/audio/nonexistent")
      assert response(conn, 404)
    end
  end
end
