defmodule BehindTheWeather.Voice.ElevenLabsTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.Voice.ElevenLabs

  describe "build_request_body/1" do
    test "builds ElevenLabs request body from script text" do
      body = ElevenLabs.build_request_body("The weather was about to change everything.")
      assert body.text == "The weather was about to change everything."
      assert body.model_id == "eleven_multilingual_v2"
      assert is_map(body.voice_settings)
      assert body.voice_settings.stability >= 0.0
      assert body.voice_settings.stability <= 1.0
    end
  end

  describe "build_request_body/2" do
    test "uses default voice settings when no opts given" do
      body = ElevenLabs.build_request_body("test", [])
      assert body.voice_settings.stability == 0.4
      assert body.voice_settings.similarity_boost == 0.75
      assert body.voice_settings.style == 0.6
    end

    test "overrides voice settings with provided opts" do
      body = ElevenLabs.build_request_body("test", stability: 0.7, style: 0.3)
      assert body.voice_settings.stability == 0.7
      assert body.voice_settings.similarity_boost == 0.75
      assert body.voice_settings.style == 0.3
    end
  end
end
