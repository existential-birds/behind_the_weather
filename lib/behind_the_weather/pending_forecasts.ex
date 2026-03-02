defmodule BehindTheWeather.PendingForecasts do
  @moduledoc false
  use GenServer

  @table __MODULE__
  @ttl_ms :timer.minutes(10)

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  def store(call_sid, audio_id) do
    expiry = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {call_sid, audio_id, expiry})
    :ok
  end

  def store_pending(call_sid) do
    expiry = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {call_sid, :pending, expiry})
    :ok
  end

  def store_failed(call_sid) do
    expiry = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {call_sid, :failed, expiry})
    :ok
  end

  def lookup(call_sid) do
    case :ets.lookup(@table, call_sid) do
      [{^call_sid, value, expiry}] ->
        if System.monotonic_time(:millisecond) <= expiry,
          do: {:ok, value},
          else: :error

      [] ->
        :error
    end
  end

  def delete(call_sid) do
    :ets.delete(@table, call_sid)
    :ok
  end

  @impl true
  def init([]) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    schedule_cleanup()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:cleanup, state) do
    now = System.monotonic_time(:millisecond)
    :ets.select_delete(@table, [{{:_, :_, :"$1"}, [{:<, :"$1", now}], [true]}])
    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, :timer.minutes(1))
end
