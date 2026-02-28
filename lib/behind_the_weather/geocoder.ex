defmodule BehindTheWeather.Geocoder do
  @moduledoc false

  use GenServer

  @table :zipcodes

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  def lookup(zip) when is_binary(zip) do
    case :ets.lookup(@table, zip) do
      [{^zip, data}] -> {:ok, data}
      [] -> {:error, :not_found}
    end
  end

  @impl true
  def init(_) do
    table = :ets.new(@table, [:named_table, :set, read_concurrency: true])
    load_data(table)
    {:ok, %{}}
  end

  defp load_data(table) do
    priv_dir = :code.priv_dir(:behind_the_weather)
    path = Path.join(priv_dir, "data/zipcodes.csv")

    path
    |> File.stream!()
    |> Stream.drop(1)
    |> Stream.each(fn line ->
      # CSV format: code,city,state,county,area_code,lat,lon
      case String.split(String.trim(line), ",") do
        [zip, city, state, _county, _area_code, lat_str, lon_str | _rest] ->
          with {lat, ""} <- Float.parse(lat_str),
               {lon, ""} <- Float.parse(lon_str) do
            :ets.insert(table, {zip, %{city: city, state: state, lat: lat, lon: lon}})
          end

        _ ->
          :ok
      end
    end)
    |> Stream.run()
  end
end
