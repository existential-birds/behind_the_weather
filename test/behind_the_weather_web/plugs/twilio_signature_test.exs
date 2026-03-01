defmodule BehindTheWeatherWeb.Plugs.TwilioSignatureTest do
  use ExUnit.Case, async: true

  alias BehindTheWeatherWeb.Plugs.TwilioSignature

  @auth_token "test_auth_token_12345"

  setup do
    original = Application.get_env(:behind_the_weather, :twilio_auth_token)
    Application.put_env(:behind_the_weather, :twilio_auth_token, @auth_token)
    on_exit(fn -> Application.put_env(:behind_the_weather, :twilio_auth_token, original) end)
    :ok
  end

  defp build_conn(method, path, params) do
    Plug.Test.conn(method, path, URI.encode_query(params))
    |> Plug.Conn.put_req_header("content-type", "application/x-www-form-urlencoded")
    |> Plug.Parsers.call(
      Plug.Parsers.init(parsers: [:urlencoded], pass: ["*/*"])
    )
  end

  defp sign(url, params, auth_token) do
    data_string =
      params
      |> Enum.sort_by(fn {key, _} -> key end)
      |> Enum.reduce(url, fn {key, val}, acc -> acc <> key <> val end)

    :crypto.mac(:hmac, :sha, auth_token, data_string)
    |> Base.encode64()
  end

  test "passes request with valid signature" do
    params = %{"CallSid" => "CA123", "Digits" => "10001"}
    url = "http://www.example.com/webhooks/twilio/gather"
    signature = sign(url, params, @auth_token)

    conn =
      build_conn(:post, "/webhooks/twilio/gather", params)
      |> Plug.Conn.put_req_header("x-twilio-signature", signature)
      |> TwilioSignature.call(TwilioSignature.init([]))

    refute conn.halted
  end

  test "rejects request with invalid signature" do
    params = %{"CallSid" => "CA123"}

    conn =
      build_conn(:post, "/webhooks/twilio/voice", params)
      |> Plug.Conn.put_req_header("x-twilio-signature", "invalid_sig")
      |> TwilioSignature.call(TwilioSignature.init([]))

    assert conn.halted
    assert conn.status == 403
  end

  test "rejects request with no signature header" do
    conn =
      build_conn(:post, "/webhooks/twilio/voice", %{})
      |> TwilioSignature.call(TwilioSignature.init([]))

    assert conn.halted
    assert conn.status == 403
  end

  test "returns 503 when auth token is not configured" do
    Application.put_env(:behind_the_weather, :twilio_auth_token, nil)

    conn =
      build_conn(:post, "/webhooks/twilio/voice", %{})
      |> TwilioSignature.call(TwilioSignature.init([]))

    assert conn.halted
    assert conn.status == 503
  end
end
