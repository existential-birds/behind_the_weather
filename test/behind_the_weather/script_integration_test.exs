defmodule BehindTheWeather.ScriptIntegrationTest do
  use ExUnit.Case

  alias BehindTheWeather.Script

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

  @location %{city: "Beverly Hills", state: "CA"}
  @weather %{
    current: %{
      name: "Tonight",
      temperature: 61,
      temperature_unit: "F",
      short_forecast: "Patchy Fog",
      detailed_forecast: "Patchy fog before 7pm. Mostly clear.",
      wind_speed: "3 mph",
      wind_direction: "WSW"
    },
    upcoming: [
      %{
        name: "Saturday",
        temperature: 75,
        temperature_unit: "F",
        short_forecast: "Sunny",
        detailed_forecast: "Sunny with a high near 75.",
        wind_speed: "5 mph",
        wind_direction: "SW"
      }
    ]
  }

  describe "generate/2" do
    test "generates script from OpenRouter", %{bypass: bypass} do
      script_text = "Tonight, in Beverly Hills, the fog rolls in..."

      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        decoded = Jason.decode!(body)
        assert decoded["model"] == "minimax/minimax-m2.5"
        assert [%{"role" => "user", "content" => content}] = decoded["messages"]
        assert content =~ "Beverly Hills"
        assert content =~ "Behind the Music"

        auth = Plug.Conn.get_req_header(conn, "authorization")
        assert auth == ["Bearer test-key"]

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{
          "choices" => [%{"message" => %{"content" => script_text}}]
        }))
      end)

      assert {:ok, ^script_text} = Script.generate(@location, @weather)
    end

    test "returns error on non-200 response", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(429, Jason.encode!(%{"error" => "rate limited"}))
      end)

      assert {:error, {:openrouter_error, 429, _}} = Script.generate(@location, @weather)
    end

    test "returns error on unexpected response body", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{"unexpected" => "format"}))
      end)

      assert {:error, {:openrouter_error, 200, _}} = Script.generate(@location, @weather)
    end
  end
end
