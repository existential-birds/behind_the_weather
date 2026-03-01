defmodule BehindTheWeather.Voice.StubProvider do
  @behaviour BehindTheWeather.Voice.Provider

  @impl true
  def synthesize(_text), do: {:ok, "stub audio data"}
end
