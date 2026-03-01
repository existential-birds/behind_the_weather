defmodule BehindTheWeather.Voice.ElevenLabs do
  @moduledoc false
  @behaviour BehindTheWeather.Voice.Provider

  @elevenlabs_base "https://api.elevenlabs.io/v1/text-to-speech"

  @impl true
  def synthesize(script_text) do
    api_key = Application.fetch_env!(:behind_the_weather, :elevenlabs_api_key)
    voice_id = Application.fetch_env!(:behind_the_weather, :elevenlabs_voice_id)
    url = "#{@elevenlabs_base}/#{voice_id}"
    body = build_request_body(script_text)

    case Req.post(url, json: body, headers: [{"xi-api-key", api_key}], receive_timeout: 30_000) do
      {:ok, %{status: 200, body: audio_data}} -> {:ok, audio_data}
      {:ok, %{status: status, body: body}} -> {:error, {:elevenlabs_error, status, body}}
      {:error, reason} -> {:error, reason}
    end
  end

  def build_request_body(text) do
    %{
      text: text,
      model_id: "eleven_multilingual_v2",
      voice_settings: %{stability: 0.4, similarity_boost: 0.75, style: 0.6}
    }
  end
end
