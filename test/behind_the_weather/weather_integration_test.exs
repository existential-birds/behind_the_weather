defmodule BehindTheWeather.WeatherIntegrationTest do
  use ExUnit.Case

  alias BehindTheWeather.Weather

  setup do
    bypass = Bypass.open()
    Application.put_env(:behind_the_weather, :nws_base_url, "http://localhost:#{bypass.port}")
    on_exit(fn -> Application.delete_env(:behind_the_weather, :nws_base_url) end)
    %{bypass: bypass}
  end

  @point_response %{
    "properties" => %{
      "forecast" => :will_be_replaced
    }
  }

  @forecast_response %{
    "properties" => %{
      "periods" => [
        %{
          "name" => "Tonight",
          "temperature" => 55,
          "temperatureUnit" => "F",
          "windSpeed" => "5 mph",
          "windDirection" => "NW",
          "shortForecast" => "Clear",
          "detailedForecast" => "Clear with a low around 55."
        },
        %{
          "name" => "Tomorrow",
          "temperature" => 72,
          "temperatureUnit" => "F",
          "windSpeed" => "10 mph",
          "windDirection" => "SW",
          "shortForecast" => "Sunny",
          "detailedForecast" => "Sunny with a high near 72."
        }
      ]
    }
  }

  describe "fetch/2" do
    test "fetches point then forecast from NWS", %{bypass: bypass} do
      forecast_path = "/gridpoints/OKX/33,37/forecast"

      point_response =
        put_in(@point_response, ["properties", "forecast"], "http://localhost:#{bypass.port}#{forecast_path}")

      Bypass.expect(bypass, "GET", "/points/40.71,-74.01", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(point_response))
      end)

      Bypass.expect(bypass, "GET", forecast_path, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(@forecast_response))
      end)

      assert {:ok, weather} = Weather.fetch(40.71, -74.01)
      assert weather.current.name == "Tonight"
      assert weather.current.temperature == 55
      assert length(weather.upcoming) == 1
      assert hd(weather.upcoming).name == "Tomorrow"
    end

    test "retries on 500 from point endpoint", %{bypass: bypass} do
      call_count = :counters.new(1, [:atomics])
      forecast_path = "/gridpoints/OKX/33,37/forecast"

      point_response =
        put_in(@point_response, ["properties", "forecast"], "http://localhost:#{bypass.port}#{forecast_path}")

      Bypass.expect(bypass, "GET", "/points/40.71,-74.01", fn conn ->
        :counters.add(call_count, 1, 1)
        count = :counters.get(call_count, 1)

        if count == 1 do
          Plug.Conn.resp(conn, 500, "Internal Server Error")
        else
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.resp(200, Jason.encode!(point_response))
        end
      end)

      Bypass.expect(bypass, "GET", forecast_path, fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(@forecast_response))
      end)

      assert {:ok, weather} = Weather.fetch(40.71, -74.01)
      assert weather.current.name == "Tonight"
      assert :counters.get(call_count, 1) == 2
    end

    test "returns error on 404 from point endpoint", %{bypass: bypass} do
      Bypass.expect(bypass, "GET", "/points/0.0,0.0", fn conn ->
        Plug.Conn.resp(conn, 404, "Not Found")
      end)

      assert {:error, {:nws_error, 404}} = Weather.fetch(0.0, 0.0)
    end

    test "returns error when forecast URL is missing from point response", %{bypass: bypass} do
      Bypass.expect(bypass, "GET", "/points/40.71,-74.01", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{"properties" => %{}}))
      end)

      assert {:error, :no_forecast_url} = Weather.fetch(40.71, -74.01)
    end

    test "retries on 500 from forecast endpoint", %{bypass: bypass} do
      call_count = :counters.new(1, [:atomics])
      forecast_path = "/gridpoints/OKX/33,37/forecast"

      point_response =
        put_in(@point_response, ["properties", "forecast"], "http://localhost:#{bypass.port}#{forecast_path}")

      Bypass.expect(bypass, "GET", "/points/40.71,-74.01", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(point_response))
      end)

      Bypass.expect(bypass, "GET", forecast_path, fn conn ->
        :counters.add(call_count, 1, 1)
        count = :counters.get(call_count, 1)

        if count == 1 do
          Plug.Conn.resp(conn, 503, "Service Unavailable")
        else
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.resp(200, Jason.encode!(@forecast_response))
        end
      end)

      assert {:ok, weather} = Weather.fetch(40.71, -74.01)
      assert weather.current.name == "Tonight"
      assert :counters.get(call_count, 1) == 2
    end
  end
end
