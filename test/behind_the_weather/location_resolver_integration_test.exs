defmodule BehindTheWeather.LocationResolverIntegrationTest do
  use ExUnit.Case

  alias BehindTheWeather.LocationResolver

  setup do
    bypass = Bypass.open()
    Application.put_env(:behind_the_weather, :openrouter_url, "http://localhost:#{bypass.port}/api/v1/chat/completions")
    Application.put_env(:behind_the_weather, :openrouter_api_key, "test-key")

    on_exit(fn ->
      Application.delete_env(:behind_the_weather, :openrouter_url)
      Application.delete_env(:behind_the_weather, :openrouter_api_key)
    end)

    %{bypass: bypass}
  end

  describe "resolve_speech/1 with LLM fallback" do
    test "falls back to LLM when zip code not found in geocoder", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        decoded = Jason.decode!(body)
        assert [%{"content" => content}] = decoded["messages"]
        assert content =~ "00000"

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{
          "choices" => [%{"message" => %{"content" => ~s|{"lat": 40.71, "lon": -74.01, "city": "New York", "state": "NY"}|}}]
        }))
      end)

      assert {:ok, %{lat: 40.71, lon: -74.01, city: "New York", state: "NY"}} =
               LocationResolver.resolve_speech("00000")
    end

    test "falls back to LLM for non-numeric speech input", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{
          "choices" => [%{"message" => %{"content" => ~s|{"lat": 45.52, "lon": -122.68, "city": "Portland", "state": "OR"}|}}]
        }))
      end)

      assert {:ok, %{lat: 45.52, lon: -122.68, city: "Portland"}} =
               LocationResolver.resolve_speech("Portland Oregon")
    end

    test "returns error when LLM returns non-200", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(500, Jason.encode!(%{"error" => "server error"}))
      end)

      assert {:error, {:openrouter_error, 500, _}} =
               LocationResolver.resolve_speech("some unknown place")
    end

    test "returns error when LLM returns unparseable content", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{
          "choices" => [%{"message" => %{"content" => "I'm not sure what you mean"}}]
        }))
      end)

      assert {:error, :invalid_response} =
               LocationResolver.resolve_speech("asdfghjkl nonsense")
    end

    test "does not call LLM when zip code found in geocoder" do
      # 10001 is a valid NYC zip in the geocoder CSV — no Bypass needed
      assert {:ok, %{city: _, state: _, lat: _, lon: _}} =
               LocationResolver.resolve_speech("10001")
    end
  end
end
