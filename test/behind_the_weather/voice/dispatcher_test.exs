defmodule BehindTheWeather.VoiceDispatcherTest do
  use ExUnit.Case

  alias BehindTheWeather.Voice

  setup do
    original = Application.get_env(:behind_the_weather, :voice_provider)

    on_exit(fn ->
      case original do
        nil -> Application.delete_env(:behind_the_weather, :voice_provider)
        val -> Application.put_env(:behind_the_weather, :voice_provider, val)
      end
    end)

    :ok
  end

  describe "synthesize/1" do
    test "delegates to the configured provider" do
      Application.put_env(
        :behind_the_weather,
        :voice_provider,
        BehindTheWeather.Voice.StubProvider
      )

      assert {:ok, "stub audio data"} = Voice.synthesize("test text")
    end

    test "defaults to ElevenLabs when no provider configured" do
      Application.delete_env(:behind_the_weather, :voice_provider)

      assert Voice.provider() == BehindTheWeather.Voice.ElevenLabs
    end
  end
end
