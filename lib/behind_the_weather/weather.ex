defmodule BehindTheWeather.Weather do
  @moduledoc false

  @nws_base "https://api.weather.gov"
  @user_agent {"user-agent", "BehindTheWeather/1.0 (behind-the-weather@example.com)"}

  def fetch(lat, lon) do
    with {:ok, point_data} <- fetch_point(lat, lon),
         forecast_url when is_binary(forecast_url) <-
           get_in(point_data, ["properties", "forecast"]),
         {:ok, forecast_data} <- fetch_forecast(forecast_url),
         {:ok, weather} <- parse_forecast(forecast_data) do
      {:ok, weather}
    else
      nil -> {:error, :no_forecast_url}
      error -> error
    end
  end

  def parse_forecast(response) do
    periods =
      get_in(response, ["properties", "periods"])
      |> Enum.map(fn p ->
        %{
          name: p["name"],
          temperature: p["temperature"],
          temperature_unit: p["temperatureUnit"],
          wind_speed: p["windSpeed"],
          wind_direction: p["windDirection"],
          short_forecast: p["shortForecast"],
          detailed_forecast: p["detailedForecast"]
        }
      end)

    case periods do
      [current | upcoming] -> {:ok, %{current: current, upcoming: upcoming}}
      [] -> {:error, :no_periods}
    end
  end

  defp fetch_point(lat, lon) do
    url = "#{@nws_base}/points/#{lat},#{lon}"

    case Req.get(url, headers: [@user_agent], receive_timeout: 5_000) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:nws_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch_forecast(url) do
    case Req.get(url, headers: [@user_agent], receive_timeout: 5_000) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:nws_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
