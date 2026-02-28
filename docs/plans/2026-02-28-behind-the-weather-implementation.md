# Behind the Weather — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a phone-callable weather report service narrated in the style of VH1's "Behind the Music."

**Architecture:** Phoenix app receives Twilio webhooks, collects zip code via DTMF, fetches weather from NWS API, generates a dramatic narrator script via OpenRouter/MiniMax M2.5, renders audio via ElevenLabs TTS, and plays it back to the caller. Hosted on Fly.io.

**Tech Stack:** Elixir/Phoenix, Twilio (TwiML webhooks), NWS API, OpenRouter, ElevenLabs, Fly.io

---

### Task 1: Scaffold Phoenix Project

**Files:**
- Create: entire Phoenix project structure via `mix phx.new`

**Step 1: Create Phoenix project (no Ecto, no mailer, no dashboard)**

Run:
```bash
cd /Users/ka/github/existential-birds/behind_the_weather
mix phx.new . --app behind_the_weather --no-ecto --no-mailer --no-dashboard --no-live
```

Accept overwrite prompts (Y).

**Step 2: Install dependencies**

Run: `mix deps.get`

**Step 3: Add req to mix.exs**

In `mix.exs`, add `{:req, "~> 0.5"}` to the `deps` function.

**Step 4: Fetch new deps**

Run: `mix deps.get`

**Step 5: Verify it compiles**

Run: `mix compile`
Expected: compiles with no errors.

**Step 6: Add runtime config for API keys**

In `config/runtime.exs`, add:

```elixir
config :behind_the_weather,
  openrouter_api_key: System.get_env("OPENROUTER_API_KEY"),
  elevenlabs_api_key: System.get_env("ELEVENLABS_API_KEY"),
  elevenlabs_voice_id: System.get_env("ELEVENLABS_VOICE_ID"),
  twilio_account_sid: System.get_env("TWILIO_ACCOUNT_SID"),
  twilio_auth_token: System.get_env("TWILIO_AUTH_TOKEN")
```

**Step 7: Remove default page controller and related files**

Delete:
- `lib/behind_the_weather_web/controllers/page_controller.ex`
- `lib/behind_the_weather_web/controllers/page_html.ex`
- `lib/behind_the_weather_web/controllers/page_html/` directory
- Remove the `get "/", PageController, :home` route from `router.ex`

**Step 8: Verify it still compiles**

Run: `mix compile`

**Step 9: Commit**

```bash
git add -A
git commit -m "feat: scaffold Phoenix project with req dependency"
```

---

### Task 2: Geocoder Module

**Files:**
- Create: `priv/data/zipcodes.csv` (bundled zip code data)
- Create: `lib/behind_the_weather/geocoder.ex`
- Create: `test/behind_the_weather/geocoder_test.exs`

**Step 1: Download zip code data**

Run:
```bash
mkdir -p priv/data
curl -sL "https://raw.githubusercontent.com/midwire/free_zipcode_data/develop/all_us_zipcodes.csv" -o priv/data/zipcodes.csv
```

Verify: `head -5 priv/data/zipcodes.csv` — should show CSV with headers like Zipcode, ZipCodeType, City, State, etc.

**Step 2: Write the failing test**

Create `test/behind_the_weather/geocoder_test.exs`:

```elixir
defmodule BehindTheWeather.GeocoderTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.Geocoder

  describe "lookup/1" do
    test "returns lat/lon/city/state for a valid zip code" do
      assert {:ok, result} = Geocoder.lookup("90210")
      assert result.city == "Beverly Hills"
      assert result.state == "CA"
      assert is_float(result.lat)
      assert is_float(result.lon)
    end

    test "returns error for invalid zip code" do
      assert {:error, :not_found} = Geocoder.lookup("00000")
    end

    test "returns error for non-5-digit input" do
      assert {:error, :not_found} = Geocoder.lookup("123")
      assert {:error, :not_found} = Geocoder.lookup("abcde")
    end
  end
end
```

**Step 3: Run test to verify it fails**

Run: `mix test test/behind_the_weather/geocoder_test.exs`
Expected: compilation error — module `BehindTheWeather.Geocoder` not found.

**Step 4: Write the Geocoder module**

Create `lib/behind_the_weather/geocoder.ex`:

```elixir
defmodule BehindTheWeather.Geocoder do
  @moduledoc false

  use GenServer

  @table :zipcodes

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  def lookup(zip) when is_binary(zip) do
    case :ets.lookup(@table, zip) do
      [{^zip, data}] -> {:ok, data}
      [] -> {:error, :not_found}
    end
  end

  @impl true
  def init(_) do
    table = :ets.new(@table, [:named_table, :set, read_concurrency: true])
    load_data(table)
    {:ok, %{}}
  end

  defp load_data(table) do
    priv_dir = :code.priv_dir(:behind_the_weather)
    path = Path.join(priv_dir, "data/zipcodes.csv")

    path
    |> File.stream!()
    |> Stream.drop(1)
    |> Stream.each(fn line ->
      case String.split(String.trim(line), ",") do
        [zip, _type, city, state, _loc_type, lat_str, lon_str | _rest] ->
          with {lat, ""} <- Float.parse(lat_str),
               {lon, ""} <- Float.parse(lon_str) do
            :ets.insert(table, {zip, %{city: city, state: state, lat: lat, lon: lon}})
          end

        _ ->
          :ok
      end
    end)
    |> Stream.run()
  end
end
```

**Step 5: Add Geocoder to application supervision tree**

In `lib/behind_the_weather/application.ex`, add `BehindTheWeather.Geocoder` to the children list:

```elixir
children = [
  BehindTheWeatherWeb.Telemetry,
  {BehindTheWeather.Geocoder, []},
  # ...existing children...
]
```

**Step 6: Run tests**

Run: `mix test test/behind_the_weather/geocoder_test.exs`
Expected: all 3 tests pass.

Note: The CSV parsing may need adjustment depending on the actual CSV format (quoted fields, etc.). If tests fail, inspect the CSV with `head -3 priv/data/zipcodes.csv` and adjust the parsing logic. Fields may be quoted — if so, add `String.trim(field, "\"")` to strip quotes.

**Step 7: Commit**

```bash
git add -A
git commit -m "feat: add geocoder module with bundled zip code data"
```

---

### Task 3: Weather Module (NWS API Client)

**Files:**
- Create: `lib/behind_the_weather/weather.ex`
- Create: `test/behind_the_weather/weather_test.exs`

**Step 1: Write the failing test**

Create `test/behind_the_weather/weather_test.exs`:

```elixir
defmodule BehindTheWeather.WeatherTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.Weather

  describe "parse_forecast/1" do
    test "extracts current period and forecast from NWS response" do
      nws_response = %{
        "properties" => %{
          "periods" => [
            %{
              "name" => "Tonight",
              "temperature" => 61,
              "temperatureUnit" => "F",
              "windSpeed" => "3 mph",
              "windDirection" => "WSW",
              "shortForecast" => "Patchy Fog",
              "detailedForecast" => "Patchy fog before 7pm. Mostly clear with a low around 61."
            },
            %{
              "name" => "Saturday",
              "temperature" => 75,
              "temperatureUnit" => "F",
              "windSpeed" => "5 mph",
              "windDirection" => "SW",
              "shortForecast" => "Sunny",
              "detailedForecast" => "Sunny with a high near 75."
            }
          ]
        }
      }

      result = Weather.parse_forecast(nws_response)

      assert result.current.name == "Tonight"
      assert result.current.temperature == 61
      assert result.current.short_forecast == "Patchy Fog"
      assert length(result.upcoming) == 1
      assert hd(result.upcoming).name == "Saturday"
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/weather_test.exs`
Expected: FAIL — module not found.

**Step 3: Write the Weather module**

Create `lib/behind_the_weather/weather.ex`:

```elixir
defmodule BehindTheWeather.Weather do
  @moduledoc false

  @nws_base "https://api.weather.gov"
  @user_agent {"user-agent", "BehindTheWeather/1.0 (behind-the-weather@example.com)"}

  def fetch(lat, lon) do
    with {:ok, point_data} <- fetch_point(lat, lon),
         forecast_url <- get_in(point_data, ["properties", "forecast"]),
         {:ok, forecast_data} <- fetch_forecast(forecast_url) do
      {:ok, parse_forecast(forecast_data)}
    end
  end

  def parse_forecast(response) do
    periods =
      get_in(response, ["properties", "periods"])
      |> Enum.map(fn p ->
        %{
          name: p["name"],
          temperature: p["temperature"],
          temperature_unit: p["temperatureUnit"],
          wind_speed: p["windSpeed"],
          wind_direction: p["windDirection"],
          short_forecast: p["shortForecast"],
          detailed_forecast: p["detailedForecast"]
        }
      end)

    %{
      current: hd(periods),
      upcoming: tl(periods)
    }
  end

  defp fetch_point(lat, lon) do
    url = "#{@nws_base}/points/#{lat},#{lon}"

    case Req.get(url, headers: [@user_agent]) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:nws_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch_forecast(url) do
    case Req.get(url, headers: [@user_agent]) do
      {:ok, %{status: 200, body: body}} -> {:ok, body}
      {:ok, %{status: status}} -> {:error, {:nws_error, status}}
      {:error, reason} -> {:error, reason}
    end
  end
end
```

**Step 4: Run test**

Run: `mix test test/behind_the_weather/weather_test.exs`
Expected: PASS — `parse_forecast/1` is a pure function, no HTTP calls.

**Step 5: Commit**

```bash
git add -A
git commit -m "feat: add weather module with NWS API client"
```

---

### Task 4: Script Module (OpenRouter Client)

**Files:**
- Create: `lib/behind_the_weather/script.ex`
- Create: `test/behind_the_weather/script_test.exs`

**Step 1: Write the failing test**

Create `test/behind_the_weather/script_test.exs`:

```elixir
defmodule BehindTheWeather.ScriptTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.Script

  describe "build_prompt/2" do
    test "builds narrator prompt with weather data and location" do
      location = %{city: "Beverly Hills", state: "CA"}

      weather = %{
        current: %{
          name: "Tonight",
          temperature: 61,
          temperature_unit: "F",
          short_forecast: "Patchy Fog",
          detailed_forecast: "Patchy fog before 7pm. Mostly clear with a low around 61.",
          wind_speed: "3 mph",
          wind_direction: "WSW"
        },
        upcoming: [
          %{
            name: "Saturday",
            temperature: 75,
            temperature_unit: "F",
            short_forecast: "Sunny",
            detailed_forecast: "Sunny with a high near 75.",
            wind_speed: "5 mph",
            wind_direction: "SW"
          }
        ]
      }

      prompt = Script.build_prompt(location, weather)

      assert prompt =~ "Beverly Hills"
      assert prompt =~ "Behind the Music"
      assert prompt =~ "61"
      assert prompt =~ "Patchy Fog"
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/script_test.exs`
Expected: FAIL — module not found.

**Step 3: Write the Script module**

Create `lib/behind_the_weather/script.ex`:

```elixir
defmodule BehindTheWeather.Script do
  @moduledoc false

  @openrouter_url "https://openrouter.ai/api/v1/chat/completions"
  @model "minimax/minimax-m2.5"

  def generate(location, weather) do
    prompt = build_prompt(location, weather)
    api_key = Application.fetch_env!(:behind_the_weather, :openrouter_api_key)

    body = %{
      model: @model,
      messages: [
        %{role: "user", content: prompt}
      ]
    }

    case Req.post(@openrouter_url,
           json: body,
           headers: [
             {"authorization", "Bearer #{api_key}"},
             {"content-type", "application/json"}
           ]
         ) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}} | _]}}} ->
        {:ok, content}

      {:ok, %{status: status, body: body}} ->
        {:error, {:openrouter_error, status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def build_prompt(location, weather) do
    current = weather.current
    upcoming_text =
      weather.upcoming
      |> Enum.take(3)
      |> Enum.map(fn p -> "#{p.name}: #{p.temperature}°#{p.temperature_unit}, #{p.short_forecast}" end)
      |> Enum.join("; ")

    """
    You are the narrator from VH1's "Behind the Music." Deliver a dramatic, \
    compelling weather report for #{location.city}, #{location.state}.

    Current conditions (#{current.name}): #{current.temperature}°#{current.temperature_unit}, \
    #{current.short_forecast}. Wind #{current.wind_speed} #{current.wind_direction}. \
    #{current.detailed_forecast}

    Coming up: #{upcoming_text}

    Use the signature storytelling style — building tension, dramatic pauses, emotional stakes. \
    Make the weather sound like the greatest story ever told. \
    Keep it under 45 seconds when read aloud (approximately 120 words). \
    End with a warm sign-off. \
    Output ONLY the narration script, no stage directions or annotations.
    """
  end
end
```

**Step 4: Run test**

Run: `mix test test/behind_the_weather/script_test.exs`
Expected: PASS — `build_prompt/2` is a pure function.

**Step 5: Commit**

```bash
git add -A
git commit -m "feat: add script module with OpenRouter client"
```

---

### Task 5: Voice Module (ElevenLabs Client)

**Files:**
- Create: `lib/behind_the_weather/voice.ex`
- Create: `test/behind_the_weather/voice_test.exs`

**Step 1: Write the failing test**

Create `test/behind_the_weather/voice_test.exs`:

```elixir
defmodule BehindTheWeather.VoiceTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.Voice

  describe "build_request_body/1" do
    test "builds ElevenLabs request body from script text" do
      body = Voice.build_request_body("The weather was about to change everything.")

      assert body.text == "The weather was about to change everything."
      assert body.model_id == "eleven_multilingual_v2"
      assert is_map(body.voice_settings)
      assert body.voice_settings.stability >= 0.0
      assert body.voice_settings.stability <= 1.0
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/voice_test.exs`
Expected: FAIL — module not found.

**Step 3: Write the Voice module**

Create `lib/behind_the_weather/voice.ex`:

```elixir
defmodule BehindTheWeather.Voice do
  @moduledoc false

  @elevenlabs_base "https://api.elevenlabs.io/v1/text-to-speech"

  def synthesize(script_text) do
    api_key = Application.fetch_env!(:behind_the_weather, :elevenlabs_api_key)
    voice_id = Application.fetch_env!(:behind_the_weather, :elevenlabs_voice_id)
    url = "#{@elevenlabs_base}/#{voice_id}"
    body = build_request_body(script_text)

    case Req.post(url,
           json: body,
           headers: [
             {"xi-api-key", api_key}
           ],
           into: :self,
           receive_timeout: 30_000
         ) do
      {:ok, %{status: 200, body: audio_data}} ->
        {:ok, audio_data}

      {:ok, %{status: status, body: body}} ->
        {:error, {:elevenlabs_error, status, body}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def build_request_body(text) do
    %{
      text: text,
      model_id: "eleven_multilingual_v2",
      voice_settings: %{
        stability: 0.4,
        similarity_boost: 0.75,
        style: 0.6
      }
    }
  end
end
```

Note: `stability: 0.4` and `style: 0.6` favor expressive/dramatic delivery. The `into: :self` streaming may need adjustment — if Req returns the body as a binary directly without streaming, remove `into: :self`. Test this during manual testing and adjust.

**Step 4: Run test**

Run: `mix test test/behind_the_weather/voice_test.exs`
Expected: PASS — `build_request_body/1` is a pure function.

**Step 5: Commit**

```bash
git add -A
git commit -m "feat: add voice module with ElevenLabs TTS client"
```

---

### Task 6: AudioStore Module

**Files:**
- Create: `lib/behind_the_weather/audio_store.ex`
- Create: `test/behind_the_weather/audio_store_test.exs`

**Step 1: Write the failing test**

Create `test/behind_the_weather/audio_store_test.exs`:

```elixir
defmodule BehindTheWeather.AudioStoreTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.AudioStore

  describe "store/1 and get/1" do
    test "stores audio data and retrieves it by id" do
      audio_data = <<0xFF, 0xFB, 0x90, 0x00>>
      {:ok, id} = AudioStore.store(audio_data)

      assert is_binary(id)
      assert {:ok, ^audio_data} = AudioStore.get(id)
    end

    test "returns error for unknown id" do
      assert {:error, :not_found} = AudioStore.get("nonexistent")
    end
  end

  describe "delete/1" do
    test "removes stored audio" do
      {:ok, id} = AudioStore.store(<<1, 2, 3>>)
      :ok = AudioStore.delete(id)
      assert {:error, :not_found} = AudioStore.get(id)
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/audio_store_test.exs`
Expected: FAIL — module not found.

**Step 3: Write the AudioStore module**

Create `lib/behind_the_weather/audio_store.ex`:

```elixir
defmodule BehindTheWeather.AudioStore do
  @moduledoc false

  use GenServer

  @table :audio_store
  @ttl_ms :timer.minutes(5)

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  def store(audio_data) when is_binary(audio_data) do
    id = Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
    expiry = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {id, audio_data, expiry})
    {:ok, id}
  end

  def get(id) when is_binary(id) do
    case :ets.lookup(@table, id) do
      [{^id, data, _expiry}] -> {:ok, data}
      [] -> {:error, :not_found}
    end
  end

  def delete(id) when is_binary(id) do
    :ets.delete(@table, id)
    :ok
  end

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :set, :public, read_concurrency: true])
    schedule_cleanup()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:cleanup, state) do
    now = System.monotonic_time(:millisecond)

    :ets.select_delete(@table, [
      {{:"$1", :_, :"$2"}, [{:<, :"$2", now}], [true]}
    ])

    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup do
    Process.send_after(self(), :cleanup, :timer.minutes(1))
  end
end
```

**Step 4: Add AudioStore to supervision tree**

In `lib/behind_the_weather/application.ex`, add `BehindTheWeather.AudioStore` to children:

```elixir
children = [
  BehindTheWeatherWeb.Telemetry,
  {BehindTheWeather.Geocoder, []},
  {BehindTheWeather.AudioStore, []},
  # ...existing children...
]
```

**Step 5: Run test**

Run: `mix test test/behind_the_weather/audio_store_test.exs`
Expected: all 3 tests pass.

**Step 6: Commit**

```bash
git add -A
git commit -m "feat: add audio store with ETS-backed temp storage and TTL cleanup"
```

---

### Task 7: Twilio Webhook Controller & TwiML

**Files:**
- Create: `lib/behind_the_weather_web/controllers/twilio_controller.ex`
- Create: `test/behind_the_weather_web/controllers/twilio_controller_test.exs`
- Modify: `lib/behind_the_weather_web/router.ex`

**Step 1: Write the failing test**

Create `test/behind_the_weather_web/controllers/twilio_controller_test.exs`:

```elixir
defmodule BehindTheWeatherWeb.TwilioControllerTest do
  use BehindTheWeatherWeb.ConnCase

  describe "POST /webhooks/twilio/voice" do
    test "returns TwiML with Gather for zip code", %{conn: conn} do
      conn = post(conn, "/webhooks/twilio/voice")
      body = response(conn, 200)

      assert response_content_type(conn, :xml)
      assert body =~ "<Response>"
      assert body =~ "<Gather"
      assert body =~ "numDigits=\"5\""
      assert body =~ "<Say>"
    end
  end

  describe "POST /webhooks/twilio/gather" do
    test "returns error TwiML for invalid zip code", %{conn: conn} do
      conn = post(conn, "/webhooks/twilio/gather", %{"Digits" => "00000"})
      body = response(conn, 200)

      assert body =~ "<Response>"
      assert body =~ "<Say>"
      assert body =~ "couldn&#39;t find"
      assert body =~ "<Redirect>"
    end
  end

  describe "GET /audio/:id" do
    test "returns stored audio file", %{conn: conn} do
      {:ok, id} = BehindTheWeather.AudioStore.store(<<0xFF, 0xFB, 0x90>>)
      conn = get(conn, "/audio/#{id}")

      assert response(conn, 200)
      assert response_content_type(conn, :binary) || get_resp_header(conn, "content-type") == ["audio/mpeg"]
    end

    test "returns 404 for unknown id", %{conn: conn} do
      conn = get(conn, "/audio/nonexistent")
      assert response(conn, 404)
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather_web/controllers/twilio_controller_test.exs`
Expected: FAIL — no route matches.

**Step 3: Add routes**

In `lib/behind_the_weather_web/router.ex`, add a new scope (outside the existing browser pipeline):

```elixir
scope "/webhooks/twilio", BehindTheWeatherWeb do
  pipe_through :api

  post "/voice", TwilioController, :voice
  post "/gather", TwilioController, :gather
end

scope "/audio", BehindTheWeatherWeb do
  get "/:id", AudioController, :show
end
```

Note: You may need to add an `:api` pipeline if one doesn't exist. Phoenix generates one by default that looks like:

```elixir
pipeline :api do
  plug :accepts, ["json"]
end
```

Modify it to also accept xml, or create a separate pipeline. For simplicity, the TwilioController will set content-type manually.

**Step 4: Write the TwilioController**

Create `lib/behind_the_weather_web/controllers/twilio_controller.ex`:

```elixir
defmodule BehindTheWeatherWeb.TwilioController do
  use BehindTheWeatherWeb, :controller

  alias BehindTheWeather.Geocoder
  alias BehindTheWeather.Weather
  alias BehindTheWeather.Script
  alias BehindTheWeather.Voice
  alias BehindTheWeather.AudioStore

  def voice(conn, _params) do
    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Matthew">Welcome to Behind the Weather. \
    Enter your 5-digit zip code, followed by the pound sign.</Say>
      <Gather numDigits="5" action="/webhooks/twilio/gather" method="POST"/>
      <Say>We didn't receive any input. Goodbye.</Say>
      <Hangup/>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  def gather(conn, %{"Digits" => digits}) do
    case Geocoder.lookup(digits) do
      {:ok, location} ->
        handle_forecast(conn, location)

      {:error, :not_found} ->
        twiml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <Response>
          <Say voice="Polly.Matthew">We couldn't find that zip code. Please try again.</Say>
          <Redirect method="POST">/webhooks/twilio/voice</Redirect>
        </Response>
        """

        conn
        |> put_resp_content_type("application/xml")
        |> send_resp(200, twiml)
    end
  end

  def gather(conn, _params) do
    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Matthew">Something went wrong. Please try again.</Say>
      <Redirect method="POST">/webhooks/twilio/voice</Redirect>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end

  defp handle_forecast(conn, location) do
    with {:ok, weather} <- Weather.fetch(location.lat, location.lon),
         {:ok, script_text} <- Script.generate(location, weather),
         {:ok, audio_data} <- Voice.synthesize(script_text),
         {:ok, audio_id} <- AudioStore.store(audio_data) do
      host = BehindTheWeatherWeb.Endpoint.url()

      twiml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <Response>
        <Say voice="Polly.Matthew">Stand by. Your forecast is being prepared.</Say>
        <Pause length="1"/>
        <Play>#{host}/audio/#{audio_id}</Play>
        <Say voice="Polly.Matthew">This has been Behind the Weather. Stay dry out there.</Say>
        <Hangup/>
      </Response>
      """

      conn
      |> put_resp_content_type("application/xml")
      |> send_resp(200, twiml)
    else
      {:error, reason} ->
        fallback_twiml(conn, location, reason)
    end
  end

  defp fallback_twiml(conn, location, _reason) do
    twiml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Response>
      <Say voice="Polly.Matthew">We're sorry, we couldn't generate your dramatic forecast \
    for #{location.city}, #{location.state} right now. Please try again later.</Say>
      <Hangup/>
    </Response>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, twiml)
  end
end
```

**Step 5: Write the AudioController**

Create `lib/behind_the_weather_web/controllers/audio_controller.ex`:

```elixir
defmodule BehindTheWeatherWeb.AudioController do
  use BehindTheWeatherWeb, :controller

  alias BehindTheWeather.AudioStore

  def show(conn, %{"id" => id}) do
    case AudioStore.get(id) do
      {:ok, audio_data} ->
        AudioStore.delete(id)

        conn
        |> put_resp_content_type("audio/mpeg")
        |> send_resp(200, audio_data)

      {:error, :not_found} ->
        send_resp(conn, 404, "Not found")
    end
  end
end
```

Note: The AudioController deletes the audio after serving it (one-time use). This prevents accumulation.

**Step 6: Run tests**

Run: `mix test test/behind_the_weather_web/controllers/twilio_controller_test.exs`

Tests may need adjustments for:
- The `:api` pipeline accepting XML responses
- Content-type assertions
- The `response_content_type` helper behavior

Fix any issues that arise. The key assertions are: correct HTTP 200 status, response contains expected TwiML elements.

**Step 7: Commit**

```bash
git add -A
git commit -m "feat: add Twilio webhook controller and audio serving endpoint"
```

---

### Task 8: Handle Async Processing (Wait Music Problem)

The current `handle_forecast/2` is synchronous — Twilio will wait for the response, but the pipeline (NWS + OpenRouter + ElevenLabs) could take 5-15 seconds. Twilio has a 15-second webhook timeout by default.

**Files:**
- Modify: `lib/behind_the_weather_web/controllers/twilio_controller.ex`

**Step 1: Refactor gather to use async Task + status polling**

The approach: when the caller enters a zip, immediately return TwiML that plays hold music and redirects to a status-check endpoint. The status-check endpoint either returns the audio (if ready) or loops back with more hold music.

Update the `gather` function's success path in `twilio_controller.ex`:

Replace `handle_forecast/2` with an async approach:

```elixir
defp handle_forecast(conn, location) do
  # Start async generation
  task_ref = make_ref() |> inspect()

  Task.start(fn ->
    result =
      with {:ok, weather} <- Weather.fetch(location.lat, location.lon),
           {:ok, script_text} <- Script.generate(location, weather),
           {:ok, audio_data} <- Voice.synthesize(script_text),
           {:ok, audio_id} <- AudioStore.store(audio_data) do
        {:ok, audio_id}
      end

    # Store the result keyed by task_ref
    AudioStore.store_result(task_ref, result)
  end)

  host = BehindTheWeatherWeb.Endpoint.url()

  twiml = """
  <?xml version="1.0" encoding="UTF-8"?>
  <Response>
    <Say voice="Polly.Matthew">Stand by. Your dramatic forecast is being prepared.</Say>
    <Play>#{host}/hold-music.mp3</Play>
    <Redirect method="POST">/webhooks/twilio/status?ref=#{task_ref}&amp;city=#{URI.encode(location.city)}&amp;state=#{URI.encode(location.state)}</Redirect>
  </Response>
  """

  conn
  |> put_resp_content_type("application/xml")
  |> send_resp(200, twiml)
end
```

Actually, this adds significant complexity. A simpler approach: Twilio's default webhook timeout is configurable, and for `<Gather>` action URLs the timeout is generous. Let's keep it synchronous but set a reasonable timeout on the Req calls.

**Revised Step 1: Keep synchronous but add timeouts**

The NWS + OpenRouter + ElevenLabs pipeline should complete in ~5-10 seconds total. Twilio will wait up to 15 seconds for the webhook response by default. Let's keep it simple:

- Add `receive_timeout: 10_000` to all Req calls
- If the pipeline fails due to timeout, use fallback TwiML

No code changes needed beyond what's already in Task 7. The `receive_timeout` is already set on the ElevenLabs call. Add it to Weather and Script modules too:

In `weather.ex`, update both `fetch_point` and `fetch_forecast`:
```elixir
Req.get(url, headers: [@user_agent], receive_timeout: 5_000)
```

In `script.ex`, update the `Req.post` call:
```elixir
Req.post(@openrouter_url, json: body, headers: [...], receive_timeout: 10_000)
```

**Step 2: Commit**

```bash
git add -A
git commit -m "feat: add request timeouts to external API calls"
```

---

### Task 9: Fly.io Deployment Configuration

**Files:**
- Create: `fly.toml`
- Create: `Dockerfile`
- Modify: `config/runtime.exs` (production host config)

**Step 1: Generate Fly.io config**

Run:
```bash
fly launch --no-deploy --name behind-the-weather
```

This generates `fly.toml` and a `Dockerfile`. Review both files.

If `fly launch` is not available or you prefer manual setup:

Create `fly.toml`:

```toml
app = "behind-the-weather"
primary_region = "iad"

[build]

[http_service]
  internal_port = 4000
  force_https = true
  auto_stop_machines = "stop"
  auto_start_machines = true
  min_machines_running = 1

[env]
  PHX_HOST = "behind-the-weather.fly.dev"
  PORT = "4000"
```

**Step 2: Create Dockerfile if not generated**

Phoenix ships a `Dockerfile` generator. Run:

```bash
mix phx.gen.release --docker
```

This creates a production-ready `Dockerfile` and `rel/` directory.

**Step 3: Set secrets on Fly.io**

Run:
```bash
fly secrets set OPENROUTER_API_KEY="your-key" ELEVENLABS_API_KEY="your-key" ELEVENLABS_VOICE_ID="your-voice-id" TWILIO_ACCOUNT_SID="your-sid" TWILIO_AUTH_TOKEN="your-token" SECRET_KEY_BASE="$(mix phx.gen.secret)"
```

**Step 4: Configure production host**

In `config/runtime.exs`, ensure the PHX_HOST is configured:

```elixir
if config_env() == :prod do
  host = System.get_env("PHX_HOST") || "behind-the-weather.fly.dev"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :behind_the_weather, BehindTheWeatherWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}, port: port],
    server: true
end
```

This may already be present from `mix phx.new`. Verify and adjust if needed.

**Step 5: Deploy**

Run:
```bash
fly deploy
```

Expected: successful deployment. Verify with `fly status` and `curl https://behind-the-weather.fly.dev/webhooks/twilio/voice -X POST`.

**Step 6: Configure Twilio webhook**

In Twilio console:
1. Buy a phone number (or use existing)
2. Set the voice webhook URL to `https://behind-the-weather.fly.dev/webhooks/twilio/voice`
3. Set method to POST

**Step 7: Commit**

```bash
git add -A
git commit -m "feat: add Fly.io deployment configuration"
```

---

### Task 10: End-to-End Manual Test

**Step 1: Test locally with ngrok**

Run in separate terminals:
```bash
# Terminal 1: start Phoenix
mix phx.server

# Terminal 2: expose via ngrok
ngrok http 4000
```

**Step 2: Configure Twilio to point at ngrok URL**

In Twilio console, set voice webhook to `https://<ngrok-id>.ngrok.io/webhooks/twilio/voice`

**Step 3: Call the Twilio number**

1. Dial the number
2. Listen for welcome prompt
3. Enter a zip code (e.g., 90210#)
4. Wait for the dramatic forecast
5. Verify audio plays and call ends

**Step 4: Test error cases**

- Enter invalid zip (00000) — should re-prompt
- No input — should say "didn't receive input" and hang up

**Step 5: Fix any issues found during testing**

Common issues to watch for:
- ElevenLabs `into: :self` streaming behavior with Req — may need to collect response body differently
- NWS API returning different JSON structure than expected
- Audio content-type issues with Twilio's `<Play>` verb
- XML escaping in city/state names with special characters

**Step 6: Final commit**

```bash
git add -A
git commit -m "fix: adjustments from end-to-end testing"
```
