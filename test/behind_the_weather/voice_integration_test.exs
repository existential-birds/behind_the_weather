defmodule BehindTheWeather.VoiceIntegrationTest do
  use ExUnit.Case

  describe "ElevenLabs.synthesize/2" do
    setup do
      bypass = Bypass.open()
      Application.put_env(:behind_the_weather, :elevenlabs_base_url, "http://localhost:#{bypass.port}")
      Application.put_env(:behind_the_weather, :elevenlabs_api_key, "test-el-key")
      Application.put_env(:behind_the_weather, :elevenlabs_voice_id, "voice123")

      on_exit(fn ->
        Application.delete_env(:behind_the_weather, :elevenlabs_base_url)
        Application.delete_env(:behind_the_weather, :elevenlabs_api_key)
        Application.delete_env(:behind_the_weather, :elevenlabs_voice_id)
      end)

      %{bypass: bypass}
    end

    test "synthesizes audio via ElevenLabs API", %{bypass: bypass} do
      audio_bytes = <<0xFF, 0xFB, 0x90, 0x00, 0x01, 0x02, 0x03>>

      Bypass.expect(bypass, "POST", "/voice123", fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        decoded = Jason.decode!(body)
        assert decoded["text"] == "Hello weather fans"
        assert decoded["model_id"] == "eleven_multilingual_v2"
        assert decoded["voice_settings"]["stability"] == 0.4

        api_key = Plug.Conn.get_req_header(conn, "xi-api-key")
        assert api_key == ["test-el-key"]

        conn
        |> Plug.Conn.put_resp_content_type("audio/mpeg")
        |> Plug.Conn.resp(200, audio_bytes)
      end)

      assert {:ok, ^audio_bytes} =
               BehindTheWeather.Voice.ElevenLabs.synthesize("Hello weather fans", [])
    end

    test "returns error on non-200 response", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/voice123", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(401, Jason.encode!(%{"error" => "unauthorized"}))
      end)

      assert {:error, {:elevenlabs_error, 401, _}} =
               BehindTheWeather.Voice.ElevenLabs.synthesize("Hello", [])
    end
  end

  describe "FishAudio.synthesize/2" do
    setup do
      bypass = Bypass.open()
      Application.put_env(:behind_the_weather, :fish_audio_base_url, "http://localhost:#{bypass.port}/v1/tts")
      Application.put_env(:behind_the_weather, :fish_audio_api_key, "test-fa-key")

      on_exit(fn ->
        Application.delete_env(:behind_the_weather, :fish_audio_base_url)
        Application.delete_env(:behind_the_weather, :fish_audio_api_key)
      end)

      %{bypass: bypass}
    end

    test "synthesizes audio via Fish Audio API", %{bypass: bypass} do
      audio_bytes = <<0xFF, 0xFB, 0x90, 0x00, 0x04, 0x05, 0x06>>

      Bypass.expect(bypass, "POST", "/v1/tts", fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        decoded = Msgpax.unpack!(body)
        assert decoded["text"] == "Hello weather fans"
        assert decoded["format"] == "mp3"

        auth = Plug.Conn.get_req_header(conn, "authorization")
        assert auth == ["Bearer test-fa-key"]

        conn
        |> Plug.Conn.put_resp_content_type("audio/mpeg")
        |> Plug.Conn.resp(200, audio_bytes)
      end)

      assert {:ok, ^audio_bytes} =
               BehindTheWeather.Voice.FishAudio.synthesize("Hello weather fans", [])
    end

    test "returns error on non-200 response", %{bypass: bypass} do
      Bypass.expect(bypass, "POST", "/v1/tts", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(500, Jason.encode!(%{"error" => "server error"}))
      end)

      assert {:error, {:fish_audio_error, 500, _}} =
               BehindTheWeather.Voice.FishAudio.synthesize("Hello", [])
    end
  end
end
