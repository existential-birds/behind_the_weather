defmodule BehindTheWeather.Voice.ElevenLabs do
  @moduledoc false
  @behaviour BehindTheWeather.Voice.Provider

  require Logger

  @default_elevenlabs_base "https://api.elevenlabs.io/v1/text-to-speech"

  @default_voice_settings %{stability: 0.4, similarity_boost: 0.75, style: 0.6}

  defp elevenlabs_base,
    do: Application.get_env(:behind_the_weather, :elevenlabs_base_url, @default_elevenlabs_base)

  def synthesize(script_text), do: synthesize(script_text, [])

  @impl true
  def synthesize(script_text, opts) do
    api_key = Application.fetch_env!(:behind_the_weather, :elevenlabs_api_key)
    voice_id = Application.fetch_env!(:behind_the_weather, :elevenlabs_voice_id)
    url = "#{elevenlabs_base()}/#{voice_id}"
    body = build_request_body(script_text, opts)

    Logger.info("ElevenLabs: synthesizing #{byte_size(script_text)} bytes of text")

    case Req.post(url, json: body, headers: [{"xi-api-key", api_key}], receive_timeout: 30_000) do
      {:ok, %{status: 200, body: audio_data}} ->
        Logger.info("ElevenLabs: success (#{byte_size(audio_data)} bytes)")
        {:ok, audio_data}

      {:ok, %{status: status, body: body}} ->
        Logger.error("ElevenLabs: error #{status}: #{inspect(body)}")
        {:error, {:elevenlabs_error, status, body}}

      {:error, reason} ->
        Logger.error("ElevenLabs: request failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  def build_request_body(text, opts \\ []) do
    voice_settings =
      @default_voice_settings
      |> merge_opt(opts, :stability)
      |> merge_opt(opts, :similarity_boost)
      |> merge_opt(opts, :style)

    %{
      text: text,
      model_id: "eleven_multilingual_v2",
      voice_settings: voice_settings
    }
  end

  defp merge_opt(settings, opts, key) do
    case Keyword.fetch(opts, key) do
      {:ok, value} -> Map.put(settings, key, value)
      :error -> settings
    end
  end
end
