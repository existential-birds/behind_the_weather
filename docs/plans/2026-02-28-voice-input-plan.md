# Voice Input Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Accept spoken zip codes and place names from callers using Twilio's built-in speech recognition, with a two-tier resolution strategy (direct digit parsing, then LLM-based lat/lon extraction).

**Architecture:** Twilio `<Gather input="dtmf speech">` handles STT. A new `LocationResolver` module does two-tier resolution: parse digits from speech text first, fall back to OpenRouter LLM for place name → lat/lon. The controller branches on `Digits` vs `SpeechResult` params.

**Tech Stack:** Elixir/Phoenix, Twilio TwiML, OpenRouter API (MiniMax M2.5), Req HTTP client

---

### Task 1: LocationResolver — Tier 1 (digit parsing)

**Files:**
- Create: `lib/behind_the_weather/location_resolver.ex`
- Create: `test/behind_the_weather/location_resolver_test.exs`

**Step 1: Write the failing tests**

```elixir
# test/behind_the_weather/location_resolver_test.exs
defmodule BehindTheWeather.LocationResolverTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.LocationResolver

  describe "parse_zip/1" do
    test "extracts 5 digits from clean numeric string" do
      assert LocationResolver.parse_zip("90210") == {:ok, "90210"}
    end

    test "extracts digits from string with spaces" do
      assert LocationResolver.parse_zip("9 0 2 1 0") == {:ok, "90210"}
    end

    test "extracts digits from string with mixed text" do
      assert LocationResolver.parse_zip("90210 is my zip") == {:ok, "90210"}
    end

    test "returns error when fewer than 5 digits" do
      assert LocationResolver.parse_zip("1234") == :error
    end

    test "returns error when more than 5 digits" do
      assert LocationResolver.parse_zip("123456") == :error
    end

    test "returns error for empty string" do
      assert LocationResolver.parse_zip("") == :error
    end

    test "returns error for text with no digits" do
      assert LocationResolver.parse_zip("Portland Oregon") == :error
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/location_resolver_test.exs`
Expected: Compilation error — `LocationResolver` module not found

**Step 3: Write minimal implementation**

```elixir
# lib/behind_the_weather/location_resolver.ex
defmodule BehindTheWeather.LocationResolver do
  @moduledoc false

  alias BehindTheWeather.Geocoder

  @doc """
  Attempts to parse exactly 5 digits from a speech transcription.
  Returns {:ok, zip_string} or :error.
  """
  def parse_zip(text) when is_binary(text) do
    digits = String.replace(text, ~r/[^\d]/, "")

    case String.length(digits) do
      5 -> {:ok, digits}
      _ -> :error
    end
  end
end
```

**Step 4: Run test to verify it passes**

Run: `mix test test/behind_the_weather/location_resolver_test.exs`
Expected: All 7 tests pass

**Step 5: Commit**

```bash
git add lib/behind_the_weather/location_resolver.ex test/behind_the_weather/location_resolver_test.exs
git commit -m "feat: add LocationResolver with Tier 1 zip digit parsing"
```

---

### Task 2: LocationResolver — resolve_speech/1 with Geocoder integration

**Files:**
- Modify: `lib/behind_the_weather/location_resolver.ex`
- Modify: `test/behind_the_weather/location_resolver_test.exs`

**Step 1: Write the failing test**

Add to `location_resolver_test.exs` (these tests need Geocoder running, so change `async: true` to `async: false`):

```elixir
  describe "resolve_speech/1" do
    test "resolves spoken digits to a location via geocoder" do
      assert {:ok, %{city: _, state: _, lat: _, lon: _}} =
               LocationResolver.resolve_speech("10001")
    end

    test "returns error for spoken digits that are not a valid zip" do
      assert {:error, _} = LocationResolver.resolve_speech("00000")
    end
  end
```

Also update the module attribute from `async: true` to `async: false`.

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/location_resolver_test.exs`
Expected: FAIL — `resolve_speech/1` undefined

**Step 3: Write minimal implementation**

Add to `location_resolver.ex`:

```elixir
  @doc """
  Resolves speech text to a location. Tries Tier 1 (digit parsing + geocoder)
  first, then falls back to Tier 2 (LLM lat/lon extraction).
  """
  def resolve_speech(text) when is_binary(text) do
    case parse_zip(text) do
      {:ok, zip} ->
        case Geocoder.lookup(zip) do
          {:ok, location} -> {:ok, location}
          {:error, :not_found} -> resolve_via_llm(text)
        end

      :error ->
        resolve_via_llm(text)
    end
  end

  defp resolve_via_llm(_text) do
    {:error, :unresolved}
  end
```

**Step 4: Run test to verify it passes**

Run: `mix test test/behind_the_weather/location_resolver_test.exs`
Expected: All 9 tests pass

**Step 5: Commit**

```bash
git add lib/behind_the_weather/location_resolver.ex test/behind_the_weather/location_resolver_test.exs
git commit -m "feat: add resolve_speech/1 with Tier 1 geocoder integration"
```

---

### Task 3: LocationResolver — Tier 2 (LLM lat/lon extraction)

**Files:**
- Modify: `lib/behind_the_weather/location_resolver.ex`
- Modify: `test/behind_the_weather/location_resolver_test.exs`

**Step 1: Write the failing test**

Add to `location_resolver_test.exs`:

```elixir
  describe "parse_llm_response/1" do
    test "parses valid JSON with lat and lon" do
      assert {:ok, %{lat: 45.5152, lon: -122.6784, city: "Portland", state: "OR"}} =
               LocationResolver.parse_llm_response(
                 ~s|{"lat": 45.5152, "lon": -122.6784, "city": "Portland", "state": "OR"}|
               )
    end

    test "parses JSON embedded in markdown code block" do
      response = """
      ```json
      {"lat": 40.6782, "lon": -73.9442, "city": "Brooklyn", "state": "NY"}
      ```
      """

      assert {:ok, %{lat: 40.6782, lon: -73.9442}} =
               LocationResolver.parse_llm_response(response)
    end

    test "returns error for invalid JSON" do
      assert {:error, :invalid_response} =
               LocationResolver.parse_llm_response("I don't understand")
    end

    test "returns error for JSON missing lat/lon" do
      assert {:error, :invalid_response} =
               LocationResolver.parse_llm_response(~s|{"city": "Portland"}|)
    end
  end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/location_resolver_test.exs --only describe:"parse_llm_response/1"`
Expected: FAIL — `parse_llm_response/1` undefined

**Step 3: Write minimal implementation**

Add to `location_resolver.ex`:

```elixir
  @doc """
  Parses an LLM response expecting JSON with lat, lon, city, state fields.
  Handles raw JSON or JSON wrapped in markdown code blocks.
  """
  def parse_llm_response(text) when is_binary(text) do
    # Strip markdown code blocks if present
    cleaned =
      case Regex.run(~r/```(?:json)?\s*\n?(.*?)\n?\s*```/s, text) do
        [_, json] -> json
        nil -> text
      end

    case Jason.decode(String.trim(cleaned)) do
      {:ok, %{"lat" => lat, "lon" => lon} = map} when is_number(lat) and is_number(lon) ->
        {:ok,
         %{
           lat: lat,
           lon: lon,
           city: Map.get(map, "city", "Unknown"),
           state: Map.get(map, "state", "")
         }}

      _ ->
        {:error, :invalid_response}
    end
  end
```

**Step 4: Run test to verify it passes**

Run: `mix test test/behind_the_weather/location_resolver_test.exs`
Expected: All 13 tests pass

**Step 5: Commit**

```bash
git add lib/behind_the_weather/location_resolver.ex test/behind_the_weather/location_resolver_test.exs
git commit -m "feat: add LLM response parsing for Tier 2 location resolution"
```

---

### Task 4: LocationResolver — LLM API call

**Files:**
- Modify: `lib/behind_the_weather/location_resolver.ex`

**Step 1: Implement resolve_via_llm/1**

Replace the stub `resolve_via_llm/1` with the real implementation. This calls OpenRouter the same way `Script.generate/2` does (see `lib/behind_the_weather/script.ex:6-27` for the pattern).

```elixir
  @openrouter_url "https://openrouter.ai/api/v1/chat/completions"
  @model "minimax/minimax-m2.5"

  defp resolve_via_llm(text) do
    api_key = Application.fetch_env!(:behind_the_weather, :openrouter_api_key)

    body = %{
      model: @model,
      messages: [
        %{
          role: "user",
          content: """
          A phone caller said: "#{text}"

          They are requesting a weather forecast for a US location. \
          Determine the location they mean and return JSON with these fields:
          {"lat": <number>, "lon": <number>, "city": "<name>", "state": "<2-letter code>"}

          Return ONLY the JSON object, nothing else.
          """
        }
      ]
    }

    case Req.post(@openrouter_url,
           json: body,
           headers: [
             {"authorization", "Bearer #{api_key}"},
             {"content-type", "application/json"}
           ],
           receive_timeout: 10_000
         ) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}} | _]}}} ->
        parse_llm_response(content)

      {:ok, %{status: status, body: resp_body}} ->
        {:error, {:openrouter_error, status, resp_body}}

      {:error, reason} ->
        {:error, reason}
    end
  end
```

**Step 2: Verify compilation**

Run: `mix compile --warnings-as-errors`
Expected: Compiles with no warnings

**Step 3: Run all LocationResolver tests**

Run: `mix test test/behind_the_weather/location_resolver_test.exs`
Expected: All tests pass (LLM call is only in `resolve_via_llm`, which is exercised through `resolve_speech` — the "00000" test will now attempt an LLM call but that's fine, it exercises the error path)

**Step 4: Commit**

```bash
git add lib/behind_the_weather/location_resolver.ex
git commit -m "feat: implement Tier 2 LLM-based location resolution via OpenRouter"
```

---

### Task 5: Update TwilioController — voice/2 Gather params

**Files:**
- Modify: `lib/behind_the_weather_web/controllers/twilio_controller.ex:13-29`
- Modify: `test/behind_the_weather_web/controllers/twilio_controller_test.exs:7-14`

**Step 1: Update the test**

Update the existing voice test to expect the new `<Gather>` attributes:

```elixir
    test "returns TwiML with Gather for zip code input (speech and dtmf)", %{conn: conn} do
      conn = post(conn, "/webhooks/twilio/voice")
      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "<Gather"
      assert body =~ ~s(input="dtmf speech")
      assert body =~ ~s(numDigits="5")
      assert body =~ ~s(speechTimeout="auto")
      assert body =~ "welcome.mp3"
    end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather_web/controllers/twilio_controller_test.exs --only describe:"POST /webhooks/twilio/voice"`
Expected: FAIL — missing `input="dtmf speech"` and `speechTimeout="auto"`

**Step 3: Update voice/2 in TwilioController**

Change line 20 in `twilio_controller.ex` from:

```elixir
      <Gather numDigits="5" action="/webhooks/twilio/gather" method="POST"/>
```

to:

```elixir
      <Gather input="dtmf speech" numDigits="5" speechTimeout="auto" language="en-US" action="/webhooks/twilio/gather" method="POST"/>
```

**Step 4: Run test to verify it passes**

Run: `mix test test/behind_the_weather_web/controllers/twilio_controller_test.exs`
Expected: All tests pass

**Step 5: Commit**

```bash
git add lib/behind_the_weather_web/controllers/twilio_controller.ex test/behind_the_weather_web/controllers/twilio_controller_test.exs
git commit -m "feat: update Gather verb to accept both DTMF and speech input"
```

---

### Task 6: Update TwilioController — gather/2 speech branch

**Files:**
- Modify: `lib/behind_the_weather_web/controllers/twilio_controller.ex:31-64`
- Modify: `test/behind_the_weather_web/controllers/twilio_controller_test.exs:17-41`

**Step 1: Write the failing tests for speech input**

Add new tests to the `"POST /webhooks/twilio/gather"` describe block:

```elixir
    test "returns hold music TwiML for valid spoken zip code", %{conn: conn} do
      conn =
        post(conn, "/webhooks/twilio/gather", %{
          "SpeechResult" => "10001",
          "CallSid" => "CA_SPEECH1"
        })

      body = response(conn, 200)
      assert body =~ "<Response>"
      assert body =~ "standby.mp3"
      assert body =~ "polycom_hold.mp3"
    end

    test "returns invalid zip TwiML for unresolvable speech", %{conn: conn} do
      # With no OpenRouter key in test, Tier 2 will fail, so this tests the error path
      conn =
        post(conn, "/webhooks/twilio/gather", %{
          "SpeechResult" => "asdfghjkl",
          "CallSid" => "CA_SPEECH2"
        })

      body = response(conn, 200)
      assert body =~ "invalid_zip.mp3" or body =~ "<Redirect"
    end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather_web/controllers/twilio_controller_test.exs`
Expected: FAIL — no `gather/2` clause matches `%{"SpeechResult" => ...}`

**Step 3: Update gather/2 to handle speech input**

Add a new `gather/2` clause for speech input. Insert **before** the existing `gather(conn, %{"Digits" => ...})` clause (line 31):

```elixir
  alias BehindTheWeather.LocationResolver

  def gather(conn, %{"SpeechResult" => speech_text, "CallSid" => call_sid}) do
    host = BehindTheWeatherWeb.Endpoint.url()

    case LocationResolver.resolve_speech(speech_text) do
      {:ok, location} ->
        Task.start(fn -> generate_and_redirect(call_sid, location, host) end)

        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/standby.mp3</Play>
          <Play loop="0">#{host}/audio/polycom_hold.mp3</Play>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)

      {:error, _reason} ->
        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Play>#{host}/audio/invalid_zip.mp3</Play>
          <Redirect method="POST">/webhooks/twilio/voice</Redirect>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)
    end
  end
```

**Step 4: Run tests to verify they pass**

Run: `mix test test/behind_the_weather_web/controllers/twilio_controller_test.exs`
Expected: All tests pass (both old DTMF tests and new speech tests)

**Step 5: Commit**

```bash
git add lib/behind_the_weather_web/controllers/twilio_controller.ex test/behind_the_weather_web/controllers/twilio_controller_test.exs
git commit -m "feat: handle speech input in gather webhook with two-tier resolution"
```

---

### Task 7: Full test suite + welcome audio placeholder

**Files:**
- No new code files

**Step 1: Run the full test suite**

Run: `mix test`
Expected: All tests pass

**Step 2: Run precommit checks**

Run: `mix precommit`
Expected: All checks pass (compile with warnings-as-errors, format, test)

**Step 3: Note about welcome audio**

The welcome audio (`priv/static/audio/welcome.mp3`) needs to be re-recorded with the updated prompt text ("say or enter your zip code"). This is a manual step — generate via ElevenLabs or record manually. The code change is complete; the audio file swap is a content update only.

**Step 4: Commit any formatting changes**

```bash
git add -A
git commit -m "chore: formatting cleanup after voice input implementation"
```

(Only if `mix format` made changes.)
