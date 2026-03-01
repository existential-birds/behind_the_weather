defmodule BehindTheWeather.Voice do
  @moduledoc false

  @provider_dirs %{
    BehindTheWeather.Voice.ElevenLabs => "elevenlabs",
    BehindTheWeather.Voice.FishAudio => "fish_audio",
    BehindTheWeather.Voice.StubProvider => "elevenlabs"
  }

  def synthesize(script_text), do: synthesize(script_text, [])

  def synthesize(script_text, opts) do
    provider().synthesize(script_text, opts)
  end

  def provider do
    Application.get_env(:behind_the_weather, :voice_provider, BehindTheWeather.Voice.ElevenLabs)
  end

  def provider_dir do
    Map.fetch!(@provider_dirs, provider())
  end

  def provider_dir(provider_name) when is_binary(provider_name) do
    case provider_name do
      "elevenlabs" -> "elevenlabs"
      "fish_audio" -> "fish_audio"
      other -> raise ArgumentError, "unknown provider: #{other}"
    end
  end
end
