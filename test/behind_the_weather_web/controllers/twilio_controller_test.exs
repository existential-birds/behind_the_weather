defmodule BehindTheWeatherWeb.TwilioControllerTest do
  use BehindTheWeatherWeb.ConnCase

  describe "POST /webhooks/twilio/voice" do
    test "returns TwiML with Gather for zip code", %{conn: conn} do
      conn = post(conn, "/webhooks/twilio/voice")
      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "<Gather"
      assert body =~ ~s(numDigits="5")
      assert body =~ "<Say"
    end
  end

  describe "POST /webhooks/twilio/gather" do
    test "returns error TwiML for invalid zip code", %{conn: conn} do
      conn = post(conn, "/webhooks/twilio/gather", %{"Digits" => "00000"})
      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "<Say"
      assert body =~ "<Redirect"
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
