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
end
