defmodule BehindTheWeather.WeatherTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.Weather

  describe "parse_forecast/1" do
    test "extracts current period and forecast from NWS response" do
      nws_response = %{
        "properties" => %{
          "periods" => [
            %{
              "name" => "Tonight",
              "temperature" => 61,
              "temperatureUnit" => "F",
              "windSpeed" => "3 mph",
              "windDirection" => "WSW",
              "shortForecast" => "Patchy Fog",
              "detailedForecast" => "Patchy fog before 7pm. Mostly clear with a low around 61."
            },
            %{
              "name" => "Saturday",
              "temperature" => 75,
              "temperatureUnit" => "F",
              "windSpeed" => "5 mph",
              "windDirection" => "SW",
              "shortForecast" => "Sunny",
              "detailedForecast" => "Sunny with a high near 75."
            }
          ]
        }
      }

      assert {:ok, result} = Weather.parse_forecast(nws_response)

      assert result.current.name == "Tonight"
      assert result.current.temperature == 61
      assert result.current.short_forecast == "Patchy Fog"
      assert length(result.upcoming) == 1
      assert hd(result.upcoming).name == "Saturday"
    end
  end
end
