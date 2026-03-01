defmodule BehindTheWeatherWeb.Plugs.TwilioSignature do
  @moduledoc false
  require Logger
  import Plug.Conn

  @behaviour Plug

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    auth_token = Application.get_env(:behind_the_weather, :twilio_auth_token)

    if is_nil(auth_token) or auth_token == "" do
      Logger.warning(
        "TWILIO_AUTH_TOKEN is not configured — rejecting webhook request. Set this env var to enable Twilio webhooks."
      )

      conn |> send_resp(503, "Webhook authentication not configured") |> halt()
    else
      validate_signature(conn, auth_token)
    end
  end

  defp validate_signature(conn, auth_token) do
    case get_req_header(conn, "x-twilio-signature") do
      [signature] ->
        expected = compute_signature(conn, auth_token)

        if Plug.Crypto.secure_compare(signature, expected) do
          conn
        else
          conn |> send_resp(403, "Forbidden") |> halt()
        end

      _ ->
        conn |> send_resp(403, "Forbidden") |> halt()
    end
  end

  defp compute_signature(conn, auth_token) do
    url = build_url(conn)

    data_string =
      conn.body_params
      |> Enum.sort_by(fn {key, _val} -> key end)
      |> Enum.reduce(url, fn {key, val}, acc -> acc <> key <> to_string(val) end)

    :crypto.mac(:hmac, :sha, auth_token, data_string)
    |> Base.encode64()
  end

  defp build_url(conn) do
    scheme =
      to_string(
        Plug.Conn.get_req_header(conn, "x-forwarded-proto") |> List.first() || conn.scheme
      )

    host = conn.host
    port = conn.port

    port_suffix =
      case {scheme, port} do
        {"https", 443} -> ""
        {"http", 80} -> ""
        {_, p} -> ":#{p}"
      end

    "#{scheme}://#{host}#{port_suffix}#{conn.request_path}#{query_string_suffix(conn)}"
  end

  defp query_string_suffix(%{query_string: ""}), do: ""
  defp query_string_suffix(%{query_string: qs}), do: "?" <> qs
end
