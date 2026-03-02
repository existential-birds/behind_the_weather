defmodule Mix.Tasks.GenerateCannedAudio do
  @shortdoc "Generates canned audio MP3 files using the configured voice provider"
  @moduledoc "Generates pre-recorded MP3 files for all canned phone messages using the configured TTS provider."

  use Mix.Task

  @messages [
    {"welcome.mp3", "Please say or enter your zip code."},
    {"no_input.mp3", "We didn't receive any input. Goodbye."},
    {"standby.mp3",
     "Now...from low-pressure longshot...to towering cumulonimbus sensation...here's the story, behind the weather."},
    {"invalid_zip.mp3", "We couldn't find that location. Please try again."},
    {"generic_error.mp3", "Something went wrong. Please try again."},
    {"goodbye.mp3", "Goodbye, and thanks for all the fish."},
    {"forecast_error.mp3",
     "We're sorry, something went wrong preparing your forecast. Please try again later."}
  ]

  @impl Mix.Task
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [provider: :string])

    Mix.Task.run("app.config")
    Application.ensure_all_started(:req)

    provider_name = opts[:provider]

    {provider, dir_name} =
      if provider_name do
        dir = BehindTheWeather.Voice.provider_dir(provider_name)

        provider_mod =
          case provider_name do
            "elevenlabs" -> BehindTheWeather.Voice.ElevenLabs
            "fish_audio" -> BehindTheWeather.Voice.FishAudio
          end

        {provider_mod, dir}
      else
        {BehindTheWeather.Voice.provider(), BehindTheWeather.Voice.provider_dir()}
      end

    output_dir = Path.join([File.cwd!(), "priv", "static", "audio", dir_name])
    File.mkdir_p!(output_dir)

    Mix.shell().info("Using voice provider: #{inspect(provider)}")
    Mix.shell().info("Output directory: #{output_dir}")

    for {filename, text} <- @messages do
      output_path = Path.join(output_dir, filename)
      Mix.shell().info("Generating #{filename}...")

      case provider.synthesize(text, stability: 0.7, similarity_boost: 0.75, style: 0.3) do
        {:ok, audio_data} ->
          File.write!(output_path, audio_data)
          Mix.shell().info("  -> Wrote #{filename} (#{byte_size(audio_data)} bytes)")

        {:error, reason} ->
          Mix.shell().error("  -> Failed: #{inspect(reason)}")
      end
    end

    Mix.shell().info("Done.")
  end
end
