defmodule BehindTheWeatherWeb.PipelineIntegrationTest do
  use BehindTheWeatherWeb.ConnCase

  alias BehindTheWeather.PendingForecasts

  setup do
    # Clear forecast cache to prevent cross-test interference
    :ets.delete_all_objects(:forecast_cache)

    nws_bypass = Bypass.open()
    openrouter_bypass = Bypass.open()
    voice_bypass = Bypass.open()
    twilio_bypass = Bypass.open()

    Application.put_env(:behind_the_weather, :nws_base_url, "http://localhost:#{nws_bypass.port}")
    Application.put_env(:behind_the_weather, :openrouter_url, "http://localhost:#{openrouter_bypass.port}/api/v1/chat/completions")
    Application.put_env(:behind_the_weather, :elevenlabs_base_url, "http://localhost:#{voice_bypass.port}")
    Application.put_env(:behind_the_weather, :twilio_api_base_url, "http://localhost:#{twilio_bypass.port}")
    Application.put_env(:behind_the_weather, :openrouter_api_key, "test-key")
    Application.put_env(:behind_the_weather, :elevenlabs_api_key, "test-el-key")
    Application.put_env(:behind_the_weather, :elevenlabs_voice_id, "voice123")
    Application.put_env(:behind_the_weather, :twilio_account_sid, "AC_TEST")
    Application.put_env(:behind_the_weather, :voice_provider, BehindTheWeather.Voice.ElevenLabs)

    on_exit(fn ->
      Application.delete_env(:behind_the_weather, :nws_base_url)
      Application.delete_env(:behind_the_weather, :openrouter_url)
      Application.delete_env(:behind_the_weather, :elevenlabs_base_url)
      Application.delete_env(:behind_the_weather, :twilio_api_base_url)
      Application.delete_env(:behind_the_weather, :openrouter_api_key)
      Application.delete_env(:behind_the_weather, :elevenlabs_api_key)
      Application.delete_env(:behind_the_weather, :elevenlabs_voice_id)
      Application.delete_env(:behind_the_weather, :twilio_account_sid)
      Application.put_env(:behind_the_weather, :voice_provider, BehindTheWeather.Voice.StubProvider)
    end)

    %{
      nws: nws_bypass,
      openrouter: openrouter_bypass,
      voice: voice_bypass,
      twilio: twilio_bypass
    }
  end

  @forecast_path "/gridpoints/OKX/33,37/forecast"

  defp stub_nws(nws_bypass, forecast_path \\ @forecast_path) do
    point_response = %{
      "properties" => %{
        "forecast" => "http://localhost:#{nws_bypass.port}#{forecast_path}"
      }
    }

    forecast_response = %{
      "properties" => %{
        "periods" => [
          %{
            "name" => "Tonight",
            "temperature" => 55,
            "temperatureUnit" => "F",
            "windSpeed" => "5 mph",
            "windDirection" => "NW",
            "shortForecast" => "Clear",
            "detailedForecast" => "Clear with a low around 55."
          },
          %{
            "name" => "Tomorrow",
            "temperature" => 72,
            "temperatureUnit" => "F",
            "windSpeed" => "10 mph",
            "windDirection" => "SW",
            "shortForecast" => "Sunny",
            "detailedForecast" => "Sunny with a high near 72."
          }
        ]
      }
    }

    Bypass.stub(nws_bypass, :any, :any, fn conn ->
      cond do
        String.starts_with?(conn.request_path, "/points/") ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.resp(200, Jason.encode!(point_response))

        conn.request_path == forecast_path ->
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.resp(200, Jason.encode!(forecast_response))
      end
    end)
  end

  defp stub_openrouter(openrouter_bypass, script_text \\ "The weather tonight is dramatic...") do
    Bypass.stub(openrouter_bypass, "POST", "/api/v1/chat/completions", fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.resp(200, Jason.encode!(%{
        "choices" => [%{"message" => %{"content" => script_text}}]
      }))
    end)
  end

  defp stub_voice(voice_bypass, audio_bytes \\ <<0xFF, 0xFB, 0x90, 0x00>>) do
    Bypass.stub(voice_bypass, "POST", "/voice123", fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("audio/mpeg")
      |> Plug.Conn.resp(200, audio_bytes)
    end)
  end

  defp stub_twilio_redirect(twilio_bypass) do
    Bypass.stub(twilio_bypass, :any, :any, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.resp(200, Jason.encode!(%{"sid" => "CA_TEST"}))
    end)
  end

  defp wait_for_forecast(call_sid, attempts \\ 100) do
    case PendingForecasts.lookup(call_sid) do
      {:ok, audio_id} when is_binary(audio_id) -> {:ok, audio_id}
      {:ok, :failed} -> {:error, :failed}
      _ when attempts > 0 ->
        Process.sleep(100)
        wait_for_forecast(call_sid, attempts - 1)
      _ -> {:error, :timeout}
    end
  end

  describe "full DTMF pipeline: gather → background task → forecast" do
    test "generates forecast for valid zip code", %{
      conn: conn,
      nws: nws,
      openrouter: openrouter,
      voice: voice,
      twilio: twilio
    } do
      stub_nws(nws)
      stub_openrouter(openrouter)
      stub_voice(voice)
      stub_twilio_redirect(twilio)

      call_sid = "CA_PIPELINE_#{System.unique_integer([:positive])}"
      params = %{"Digits" => "10001", "CallSid" => call_sid}

      # Step 1: POST gather with valid zip
      conn =
        conn
        |> sign_twilio("/webhooks/twilio/gather", params)
        |> post("/webhooks/twilio/gather", params)

      body = response(conn, 200)
      assert body =~ "standby.mp3"
      assert body =~ "polycom_hold.mp3"

      # Step 2: Wait for background task to complete
      assert {:ok, audio_id} = wait_for_forecast(call_sid)

      # Step 3: POST forecast to get the audio
      forecast_params = %{"CallSid" => call_sid}

      forecast_conn =
        build_conn()
        |> sign_twilio("/webhooks/twilio/forecast", forecast_params)
        |> post("/webhooks/twilio/forecast", forecast_params)

      forecast_body = response(forecast_conn, 200)
      assert forecast_body =~ audio_id
      assert forecast_body =~ "goodbye.mp3"
      assert forecast_body =~ "<Hangup/>"
    end

    test "returns error TwiML when NWS is down", %{
      conn: conn,
      nws: nws,
      twilio: twilio
    } do
      Bypass.stub(nws, :any, :any, fn conn ->
        Plug.Conn.resp(conn, 404, "Not Found")
      end)

      stub_twilio_redirect(twilio)

      call_sid = "CA_NWS_ERR_#{System.unique_integer([:positive])}"
      params = %{"Digits" => "10001", "CallSid" => call_sid}

      conn
      |> sign_twilio("/webhooks/twilio/gather", params)
      |> post("/webhooks/twilio/gather", params)

      assert {:error, :failed} = wait_for_forecast(call_sid)

      forecast_params = %{"CallSid" => call_sid}

      forecast_conn =
        build_conn()
        |> sign_twilio("/webhooks/twilio/forecast", forecast_params)
        |> post("/webhooks/twilio/forecast", forecast_params)

      assert response(forecast_conn, 200) =~ "forecast_error.mp3"
    end

    test "returns error TwiML when script generation fails", %{
      conn: conn,
      nws: nws,
      openrouter: openrouter,
      twilio: twilio
    } do
      stub_nws(nws)

      Bypass.stub(openrouter, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(500, Jason.encode!(%{"error" => "server error"}))
      end)

      stub_twilio_redirect(twilio)

      call_sid = "CA_SCRIPT_ERR_#{System.unique_integer([:positive])}"
      params = %{"Digits" => "10001", "CallSid" => call_sid}

      conn
      |> sign_twilio("/webhooks/twilio/gather", params)
      |> post("/webhooks/twilio/gather", params)

      assert {:error, :failed} = wait_for_forecast(call_sid)
    end

    test "returns error TwiML when voice synthesis fails", %{
      conn: conn,
      nws: nws,
      openrouter: openrouter,
      voice: voice,
      twilio: twilio
    } do
      stub_nws(nws)
      stub_openrouter(openrouter)

      Bypass.stub(voice, "POST", "/voice123", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(500, "Voice Error")
      end)

      stub_twilio_redirect(twilio)

      call_sid = "CA_VOICE_ERR_#{System.unique_integer([:positive])}"
      params = %{"Digits" => "10001", "CallSid" => call_sid}

      conn
      |> sign_twilio("/webhooks/twilio/gather", params)
      |> post("/webhooks/twilio/gather", params)

      assert {:error, :failed} = wait_for_forecast(call_sid)
    end
  end

  describe "full speech pipeline: gather → LLM resolve → forecast" do
    test "resolves speech via LLM and generates forecast", %{
      conn: conn,
      nws: nws,
      openrouter: openrouter,
      voice: voice,
      twilio: twilio
    } do
      stub_nws(nws)
      stub_voice(voice)
      stub_twilio_redirect(twilio)

      # OpenRouter handles both location resolution AND script generation
      call_count = :counters.new(1, [:atomics])

      Bypass.stub(openrouter, "POST", "/api/v1/chat/completions", fn conn ->
        :counters.add(call_count, 1, 1)
        count = :counters.get(call_count, 1)

        response =
          if count == 1 do
            # First call: location resolution
            %{"choices" => [%{"message" => %{"content" => ~s|{"lat": 40.71, "lon": -74.01, "city": "New York", "state": "NY"}|}}]}
          else
            # Second call: script generation
            %{"choices" => [%{"message" => %{"content" => "A dramatic weather tale..."}}]}
          end

        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(response))
      end)

      call_sid = "CA_SPEECH_#{System.unique_integer([:positive])}"
      params = %{"SpeechResult" => "New York City", "CallSid" => call_sid}

      conn
      |> sign_twilio("/webhooks/twilio/gather", params)
      |> post("/webhooks/twilio/gather", params)

      assert {:ok, _audio_id} = wait_for_forecast(call_sid)
      # Both location resolution and script generation happened
      assert :counters.get(call_count, 1) == 2
    end

    test "returns error when speech resolution fails", %{
      conn: conn,
      openrouter: openrouter,
      twilio: twilio
    } do
      Bypass.stub(openrouter, "POST", "/api/v1/chat/completions", fn conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.resp(200, Jason.encode!(%{
          "choices" => [%{"message" => %{"content" => "I don't understand that location"}}]
        }))
      end)

      stub_twilio_redirect(twilio)

      call_sid = "CA_SPEECH_ERR_#{System.unique_integer([:positive])}"
      params = %{"SpeechResult" => "xyzzy nonsense", "CallSid" => call_sid}

      conn
      |> sign_twilio("/webhooks/twilio/gather", params)
      |> post("/webhooks/twilio/gather", params)

      assert {:error, :failed} = wait_for_forecast(call_sid)
    end
  end

  describe "forecast cache integration" do
    test "uses cached audio on second request to same location", %{
      nws: nws,
      openrouter: openrouter,
      voice: voice,
      twilio: twilio
    } do
      nws_call_count = :counters.new(1, [:atomics])

      # Track NWS calls
      point_response = %{
        "properties" => %{
          "forecast" => "http://localhost:#{nws.port}#{@forecast_path}"
        }
      }

      forecast_response = %{
        "properties" => %{
          "periods" => [
            %{
              "name" => "Tonight",
              "temperature" => 55,
              "temperatureUnit" => "F",
              "windSpeed" => "5 mph",
              "windDirection" => "NW",
              "shortForecast" => "Clear",
              "detailedForecast" => "Clear with a low around 55."
            },
            %{
              "name" => "Tomorrow",
              "temperature" => 72,
              "temperatureUnit" => "F",
              "windSpeed" => "10 mph",
              "windDirection" => "SW",
              "shortForecast" => "Sunny",
              "detailedForecast" => "Sunny."
            }
          ]
        }
      }

      Bypass.stub(nws, :any, :any, fn conn ->
        if String.starts_with?(conn.request_path, "/points/") do
          :counters.add(nws_call_count, 1, 1)

          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.resp(200, Jason.encode!(point_response))
        else
          conn
          |> Plug.Conn.put_resp_content_type("application/json")
          |> Plug.Conn.resp(200, Jason.encode!(forecast_response))
        end
      end)

      stub_openrouter(openrouter)
      stub_voice(voice)
      stub_twilio_redirect(twilio)

      # First request
      call_sid_1 = "CA_CACHE1_#{System.unique_integer([:positive])}"
      params_1 = %{"Digits" => "10001", "CallSid" => call_sid_1}

      build_conn()
      |> sign_twilio("/webhooks/twilio/gather", params_1)
      |> post("/webhooks/twilio/gather", params_1)

      assert {:ok, _} = wait_for_forecast(call_sid_1)
      first_nws_count = :counters.get(nws_call_count, 1)
      assert first_nws_count > 0

      # Second request — same zip code, should hit cache
      call_sid_2 = "CA_CACHE2_#{System.unique_integer([:positive])}"
      params_2 = %{"Digits" => "10001", "CallSid" => call_sid_2}

      build_conn()
      |> sign_twilio("/webhooks/twilio/gather", params_2)
      |> post("/webhooks/twilio/gather", params_2)

      assert {:ok, _} = wait_for_forecast(call_sid_2)

      # NWS should NOT have been called again
      assert :counters.get(nws_call_count, 1) == first_nws_count
    end
  end
end
