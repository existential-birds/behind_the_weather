defmodule BehindTheWeather.Voice.StubProvider do
  @behaviour BehindTheWeather.Voice.Provider

  @impl true
  def synthesize(_text, _opts), do: {:ok, "stub audio data"}
end
