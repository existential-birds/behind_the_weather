defmodule BehindTheWeather.Voice do
  @moduledoc false

  def synthesize(script_text) do
    provider().synthesize(script_text)
  end

  def provider do
    Application.get_env(:behind_the_weather, :voice_provider, BehindTheWeather.Voice.ElevenLabs)
  end
end
