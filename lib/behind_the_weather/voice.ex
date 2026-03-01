defmodule BehindTheWeather.Voice do
  @moduledoc false

  def synthesize(script_text), do: synthesize(script_text, [])

  def synthesize(script_text, opts) do
    provider().synthesize(script_text, opts)
  end

  def provider do
    Application.get_env(:behind_the_weather, :voice_provider, BehindTheWeather.Voice.ElevenLabs)
  end
end
