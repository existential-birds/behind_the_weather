defmodule Mix.Tasks.GenerateCannedAudio do
  @shortdoc "Generates canned audio MP3 files using ElevenLabs API"
  @moduledoc "Generates pre-recorded MP3 files for all canned phone messages using the ElevenLabs TTS API."

  use Mix.Task

  @messages [
    {"welcome.mp3", "Please say or enter your zip code."},
    {"no_input.mp3", "We didn't receive any input. Goodbye."},
    {"standby.mp3",
     "Now, from low-pressure longshot to towering cumulonimbus sensation — here's the story behind the weather."},
    {"invalid_zip.mp3", "We couldn't find that location. Please try again."},
    {"generic_error.mp3", "Something went wrong. Please try again."},
    {"goodbye.mp3", "Goodbye, and thanks for all the fish."},
    {"forecast_error.mp3",
     "We're sorry, something went wrong preparing your forecast. Please try again later."}
  ]

  @elevenlabs_base "https://api.elevenlabs.io/v1/text-to-speech"

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("app.config")
    Application.ensure_all_started(:req)

    api_key = Application.fetch_env!(:behind_the_weather, :elevenlabs_api_key)
    voice_id = Application.fetch_env!(:behind_the_weather, :elevenlabs_voice_id)
    output_dir = Path.join([File.cwd!(), "priv", "static", "audio"])
    File.mkdir_p!(output_dir)

    url = "#{@elevenlabs_base}/#{voice_id}"

    for {filename, text} <- @messages do
      output_path = Path.join(output_dir, filename)
      Mix.shell().info("Generating #{filename}...")

      body = %{
        text: text,
        model_id: "eleven_multilingual_v2",
        voice_settings: %{stability: 0.7, similarity_boost: 0.75, style: 0.3}
      }

      case Req.post(url, json: body, headers: [{"xi-api-key", api_key}], receive_timeout: 30_000) do
        {:ok, %{status: 200, body: audio_data}} ->
          File.write!(output_path, audio_data)
          Mix.shell().info("  -> Wrote #{filename} (#{byte_size(audio_data)} bytes)")

        {:ok, %{status: status, body: resp_body}} ->
          Mix.shell().error("  -> Failed (HTTP #{status}): #{inspect(resp_body)}")

        {:error, reason} ->
          Mix.shell().error("  -> Error: #{inspect(reason)}")
      end
    end

    Mix.shell().info("Done.")
  end
end
