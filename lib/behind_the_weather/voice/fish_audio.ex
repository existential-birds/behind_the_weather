defmodule BehindTheWeather.Voice.FishAudio do
  @moduledoc false
  @behaviour BehindTheWeather.Voice.Provider

  @fish_audio_base "https://api.fish.audio/v1/tts"

  def synthesize(script_text), do: synthesize(script_text, [])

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

    case Req.post(@fish_audio_base, body: body, headers: headers, receive_timeout: 30_000) do
      {:ok, %{status: 200, body: audio_data}} -> {:ok, audio_data}
      {:ok, %{status: status, body: body}} -> {:error, {:fish_audio_error, status, body}}
      {:error, reason} -> {:error, reason}
    end
  end

  def build_request_body(text) do
    request = %{
      "text" => text,
      "format" => "mp3",
      "mp3_bitrate" => 128,
      "chunk_length" => 300,
      "latency" => "normal"
    }

    request =
      case Application.get_env(:behind_the_weather, :fish_audio_reference_id) do
        nil -> request
        ref_id -> Map.put(request, "reference_id", ref_id)
      end

    Msgpax.pack!(request, iodata: false)
  end
end
