defmodule BehindTheWeather.ForecastCache do
  @moduledoc """
  Caches synthesized audio forecasts by location to avoid redundant
  Weather API, LLM script generation, and voice synthesis calls.

  Coordinates are truncated to 2 decimal places (~1.1km resolution)
  so nearby requests share cache entries. Entries expire after 60
  minutes, aligning with hourly weather forecast updates.
  """
  use GenServer

  @table :forecast_cache
  @ttl_ms :timer.minutes(60)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  @doc "Looks up a cached forecast for the given coordinates. Returns `{:ok, audio}` on hit, `:miss` on expiry or absence."
  @spec get(number(), number()) :: {:ok, binary()} | :miss
  def get(lat, lon) do
    key = cache_key(lat, lon)

    case :ets.lookup(@table, key) do
      [{^key, audio, expiry}] ->
        if System.monotonic_time(:millisecond) < expiry,
          do: {:ok, audio},
          else: :miss

      [] ->
        :miss
    end
  end

  @doc "Stores synthesized audio for the given coordinates. TTL defaults to 60 minutes."
  @spec put(number(), number(), binary(), non_neg_integer()) :: :ok
  def put(lat, lon, audio_data, ttl_ms \\ @ttl_ms)
      when is_binary(audio_data) and is_integer(ttl_ms) and ttl_ms >= 0 do
    key = cache_key(lat, lon)
    expiry = System.monotonic_time(:millisecond) + ttl_ms
    :ets.insert(@table, {key, audio_data, expiry})
    :ok
  end

  # Truncate to 2 decimal places for consistent cache keys.
  # Using trunc instead of Float.round avoids banker's rounding
  # which can produce different keys at 0.5 boundaries.
  defp cache_key(lat, lon), do: {trunc_coord(lat), trunc_coord(lon)}
  defp trunc_coord(val), do: trunc(val * 100) / 100

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :set, :public, read_concurrency: true])
    schedule_cleanup()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:cleanup, state) do
    now = System.monotonic_time(:millisecond)
    :ets.select_delete(@table, [{{:"$1", :_, :"$2"}, [{:"=<", :"$2", now}], [true]}])
    schedule_cleanup()
    {:noreply, state}
  end

  @impl true
  def handle_info(_msg, state), do: {:noreply, state}

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, :timer.minutes(1))
end
