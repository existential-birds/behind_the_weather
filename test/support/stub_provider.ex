defmodule BehindTheWeather.Voice.StubProvider do
  @behaviour BehindTheWeather.Voice.Provider

  def synthesize(text), do: synthesize(text, [])

  @impl true
  def synthesize(_text, _opts), do: {:ok, "stub audio data"}
end
