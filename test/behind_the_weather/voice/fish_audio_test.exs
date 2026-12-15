defmodule BehindTheWeather.Voice.FishAudioTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.Voice.FishAudio

  describe "build_request_body/1" do
    test "builds MessagePack-encoded request body with default temperature and top_p" do
      body = FishAudio.build_request_body("A storm approaches from the west.")
      {:ok, decoded} = Msgpax.unpack(body)

      assert decoded["text"] == "A storm approaches from the west."
      assert decoded["format"] == "mp3"
      assert decoded["mp3_bitrate"] == 128
      assert decoded["temperature"] == 1.0
      assert decoded["top_p"] == 0.9
    end

    test "uses configured temperature and top_p" do
      Application.put_env(:behind_the_weather, :fish_audio_temperature, 0.9)
      Application.put_env(:behind_the_weather, :fish_audio_top_p, 0.85)

      body = FishAudio.build_request_body("Hello world.")
      {:ok, decoded} = Msgpax.unpack(body)

      assert decoded["temperature"] == 0.9
      assert decoded["top_p"] == 0.85
    after
      Application.delete_env(:behind_the_weather, :fish_audio_temperature)
      Application.delete_env(:behind_the_weather, :fish_audio_top_p)
    end

    test "includes reference_id when configured" do
      Application.put_env(:behind_the_weather, :fish_audio_reference_id, "test-voice-123")

      body = FishAudio.build_request_body("Hello world.")
      {:ok, decoded} = Msgpax.unpack(body)

      assert decoded["reference_id"] == "test-voice-123"
    after
      Application.delete_env(:behind_the_weather, :fish_audio_reference_id)
    end
  end
end
