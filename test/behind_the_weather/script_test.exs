defmodule BehindTheWeather.ScriptTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.Script

  describe "build_prompt/2" do
    test "builds narrator prompt with weather data and location" do
      location = %{city: "Beverly Hills", state: "CA"}

      weather = %{
        current: %{
          name: "Tonight",
          temperature: 61,
          temperature_unit: "F",
          short_forecast: "Patchy Fog",
          detailed_forecast:
            "Patchy fog before 7pm. Mostly clear with a low around 61.",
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

      prompt = Script.build_prompt(location, weather)
      assert prompt =~ "Beverly Hills"
      assert prompt =~ "Behind the Music"
      assert prompt =~ "61"
      assert prompt =~ "Patchy Fog"
    end
  end
end
