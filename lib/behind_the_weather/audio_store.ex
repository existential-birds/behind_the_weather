defmodule BehindTheWeather.AudioStore do
  @moduledoc false
  use GenServer

  @table :audio_store
  @ttl_ms :timer.minutes(5)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  def store(audio_data) when is_binary(audio_data) do
    id = Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
    expiry = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {id, audio_data, expiry})
    {:ok, id}
  end

  def get(id) when is_binary(id) do
    case :ets.lookup(@table, id) do
      [{^id, data, expiry}] ->
        if System.monotonic_time(:millisecond) <= expiry,
          do: {:ok, data},
          else: {:error, :not_found}

      [] ->
        {:error, :not_found}
    end
  end

  def delete(id) when is_binary(id) do
    :ets.delete(@table, id)
    :ok
  end

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :set, :public, read_concurrency: true])
    schedule_cleanup()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:cleanup, state) do
    now = System.monotonic_time(:millisecond)
    :ets.select_delete(@table, [{{:"$1", :_, :"$2"}, [{:<, :"$2", now}], [true]}])
    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, :timer.minutes(1))
end
