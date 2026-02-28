defmodule BehindTheWeather.PendingForecasts do
  use GenServer

  @table __MODULE__

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  def store(call_sid, audio_id) do
    :ets.insert(@table, {call_sid, audio_id})
    :ok
  end

  def lookup(call_sid) do
    case :ets.lookup(@table, call_sid) do
      [{^call_sid, audio_id}] -> {:ok, audio_id}
      [] -> :error
    end
  end

  def delete(call_sid) do
    :ets.delete(@table, call_sid)
    :ok
  end

  @impl true
  def init([]) do
    :ets.new(@table, [:named_table, :public, :set])
    {:ok, %{}}
  end
end
