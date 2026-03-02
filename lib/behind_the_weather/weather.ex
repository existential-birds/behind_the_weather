defmodule BehindTheWeather.Weather do
  @moduledoc false

  require Logger

  @default_nws_base "https://api.weather.gov"
  @user_agent {"user-agent", "BehindTheWeather/1.0 (legal@existentialbirds.com)"}

  def fetch(lat, lon) do
    Logger.info("Weather.fetch: fetching forecast for #{lat}, #{lon}")

    with {:ok, point_data} <- fetch_point(lat, lon),
         forecast_url when is_binary(forecast_url) <-
           get_in(point_data, ["properties", "forecast"]),
         {:ok, forecast_data} <- fetch_forecast(forecast_url),
         {:ok, weather} <- parse_forecast(forecast_data) do
      Logger.info("Weather.fetch: success")
      {:ok, weather}
    else
      nil ->
        Logger.error("Weather.fetch: no forecast URL in NWS point data")
        {:error, :no_forecast_url}

      {:error, reason} = error ->
        Logger.error("Weather.fetch: failed: #{inspect(reason)}")
        error
    end
  end

  def parse_forecast(response) do
    case get_in(response, ["properties", "periods"]) do
      periods when is_list(periods) ->
        mapped =
          Enum.map(periods, fn p ->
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

        case mapped do
          [current | upcoming] -> {:ok, %{current: current, upcoming: upcoming}}
          [] -> {:error, :no_periods}
        end

      _ ->
        {:error, :no_periods}
    end
  end

  defp nws_base, do: Application.get_env(:behind_the_weather, :nws_base_url, @default_nws_base)

  defp fetch_point(lat, lon) do
    url = "#{nws_base()}/points/#{lat},#{lon}"
    nws_get(url, "points")
  end

  defp fetch_forecast(url) do
    nws_get(url, "forecast")
  end

  defp nws_get(url, label, retries \\ 2) do
    case Req.get(url, headers: [@user_agent], receive_timeout: 15_000) do
      {:ok, %{status: 200, body: body}} ->
        {:ok, body}

      {:ok, %{status: status}} when status >= 500 and retries > 0 ->
        Logger.warning("NWS #{label} returned #{status}, retrying (#{retries} left)")
        Process.sleep(500)
        nws_get(url, label, retries - 1)

      {:ok, %{status: status}} ->
        {:error, {:nws_error, status}}

      {:error, %Req.TransportError{reason: :timeout}} when retries > 0 ->
        Logger.warning("NWS #{label} timed out, retrying (#{retries} left)")
        nws_get(url, label, retries - 1)

      {:error, reason} ->
        {:error, reason}
    end
  end
end
