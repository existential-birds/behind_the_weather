defmodule BehindTheWeather.Voice.FishAudio do
  @moduledoc false
  @behaviour BehindTheWeather.Voice.Provider

  require Logger

  @default_fish_audio_base "https://api.fish.audio/v1/tts"

  defp fish_audio_base,
    do: Application.get_env(:behind_the_weather, :fish_audio_base_url, @default_fish_audio_base)

  @impl true
  def synthesize(script_text, _opts) do
    api_key = Application.fetch_env!(:behind_the_weather, :fish_audio_api_key)
    model_id = Application.get_env(:behind_the_weather, :fish_audio_model_id, "s1")
    body = build_request_body(script_text)

    headers = [
      {"authorization", "Bearer #{api_key}"},
      {"content-type", "application/msgpack"},
      {"model", model_id}
    ]

    Logger.info("FishAudio: synthesizing #{byte_size(script_text)} bytes of text")

    case Req.post(fish_audio_base(), body: body, headers: headers, receive_timeout: 30_000) do
      {:ok, %{status: 200, body: audio_data}} ->
        Logger.info("FishAudio: success (#{byte_size(audio_data)} bytes)")
        {:ok, audio_data}

      {:ok, %{status: status, body: body}} ->
        Logger.error("FishAudio: error #{status}: #{inspect(body)}")
        {:error, {:fish_audio_error, status, body}}

      {:error, reason} ->
        Logger.error("FishAudio: request failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  def build_request_body(text) do
    reference_id = Application.get_env(:behind_the_weather, :fish_audio_reference_id)
    temperature = Application.get_env(:behind_the_weather, :fish_audio_temperature, 1.0)
    top_p = Application.get_env(:behind_the_weather, :fish_audio_top_p, 0.85)

    request = %{
      "text" => text,
      "format" => "mp3",
      "mp3_bitrate" => 128,
      "chunk_length" => 300,
      "latency" => "normal",
      "temperature" => temperature,
      "top_p" => top_p,
      "prosody" => %{"speed" => 1.0, "volume" => 0}
    }

    request =
      if reference_id, do: Map.put(request, "reference_id", reference_id), else: request

    Msgpax.pack!(request, iodata: false)
  end
end
