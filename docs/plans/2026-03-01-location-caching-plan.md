# Location-Based Forecast Caching Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Cache generated forecast audio by location to eliminate redundant OpenRouter and ElevenLabs API calls.

**Architecture:** New `ForecastCache` GenServer with ETS table keyed by rounded `{lat, lon}`. On cache hit in `generate_and_redirect`, skip the Weather→Script→Voice pipeline entirely. Follows the same pattern as the existing `AudioStore` module.

**Tech Stack:** Elixir GenServer, ETS, ExUnit

---

### Task 1: ForecastCache Module — Tests

**Files:**
- Create: `test/behind_the_weather/forecast_cache_test.exs`

**Step 1: Write the test file**

```elixir
defmodule BehindTheWeather.ForecastCacheTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.ForecastCache

  describe "put/3 and get/2" do
    test "stores and retrieves audio by lat/lon" do
      audio = <<0xFF, 0xFB, 0x90, 0x00>>
      :ok = ForecastCache.put(40.7128, -74.0060, audio)
      assert {:ok, ^audio} = ForecastCache.get(40.7128, -74.0060)
    end

    test "returns :miss for unknown location" do
      assert :miss = ForecastCache.get(0.0, 0.0)
    end

    test "rounds coordinates to 2 decimal places for cache key" do
      audio = <<1, 2, 3>>
      :ok = ForecastCache.put(40.7128, -74.0060, audio)
      # 40.71 rounds same as 40.7128, so this should hit
      assert {:ok, ^audio} = ForecastCache.get(40.7149, -74.0021)
    end

    test "different rounded coordinates are separate entries" do
      audio_a = <<1, 2, 3>>
      audio_b = <<4, 5, 6>>
      :ok = ForecastCache.put(40.71, -74.00, audio_a)
      :ok = ForecastCache.put(41.88, -87.63, audio_b)
      assert {:ok, ^audio_a} = ForecastCache.get(40.71, -74.00)
      assert {:ok, ^audio_b} = ForecastCache.get(41.88, -87.63)
    end
  end
end
```

**Step 2: Run test to verify it fails**

Run: `mix test test/behind_the_weather/forecast_cache_test.exs`
Expected: Compilation error — `ForecastCache` module does not exist

**Step 3: Commit**

```bash
git add test/behind_the_weather/forecast_cache_test.exs
git commit -m "test: add ForecastCache tests"
```

---

### Task 2: ForecastCache Module — Implementation

**Files:**
- Create: `lib/behind_the_weather/forecast_cache.ex`

**Step 1: Write the module**

Model this on `lib/behind_the_weather/audio_store.ex` (same GenServer + ETS + cleanup pattern).

```elixir
defmodule BehindTheWeather.ForecastCache do
  @moduledoc false
  use GenServer

  @table :forecast_cache
  @ttl_ms :timer.minutes(60)

  def start_link(_opts), do: GenServer.start_link(__MODULE__, [], name: __MODULE__)

  def get(lat, lon) do
    key = cache_key(lat, lon)

    case :ets.lookup(@table, key) do
      [{^key, audio, expiry}] ->
        if System.monotonic_time(:millisecond) <= expiry,
          do: {:ok, audio},
          else: :miss

      [] ->
        :miss
    end
  end

  def put(lat, lon, audio_data) when is_binary(audio_data) do
    key = cache_key(lat, lon)
    expiry = System.monotonic_time(:millisecond) + @ttl_ms
    :ets.insert(@table, {key, audio_data, expiry})
    :ok
  end

  defp cache_key(lat, lon), do: {Float.round(lat / 1, 2), Float.round(lon / 1, 2)}

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :set, :public, read_concurrency: true])
    schedule_cleanup()
    {:ok, %{}}
  end

  @impl true
  def handle_info(:cleanup, state) do
    now = System.monotonic_time(:millisecond)
    :ets.select_delete(@table, [{{:"$1", :_, :"$2"}, [{:<, :"$2", now}], [true]}])
    schedule_cleanup()
    {:noreply, state}
  end

  defp schedule_cleanup, do: Process.send_after(self(), :cleanup, :timer.minutes(5))
end
```

Note on `cache_key`: `Float.round(lat / 1, 2)` ensures the input is a float before rounding. If `lat` is already a float, `lat / 1` is a no-op. If it's an integer, it converts it.

**Step 2: Run tests to verify they pass**

Run: `mix test test/behind_the_weather/forecast_cache_test.exs`
Expected: All 4 tests pass

**Step 3: Commit**

```bash
git add lib/behind_the_weather/forecast_cache.ex
git commit -m "feat: add ForecastCache GenServer with ETS and TTL"
```

---

### Task 3: Add ForecastCache to Supervision Tree

**Files:**
- Modify: `lib/behind_the_weather/application.ex:14` (add to children list)

**Step 1: Add ForecastCache to children list**

In `lib/behind_the_weather/application.ex`, add `{BehindTheWeather.ForecastCache, []}` to the `children` list, right after `PendingForecasts`:

```elixir
    children = [
      BehindTheWeatherWeb.Telemetry,
      {BehindTheWeather.Geocoder, []},
      {BehindTheWeather.AudioStore, []},
      {BehindTheWeather.PendingForecasts, []},
      {BehindTheWeather.ForecastCache, []},          # <-- ADD THIS LINE
      {Task.Supervisor, name: BehindTheWeather.TaskSupervisor, max_children: 20},
      ...
```

**Step 2: Run full test suite to verify nothing breaks**

Run: `mix test`
Expected: All tests pass (existing + new ForecastCache tests)

**Step 3: Commit**

```bash
git add lib/behind_the_weather/application.ex
git commit -m "feat: add ForecastCache to supervision tree"
```

---

### Task 4: Integrate Cache into Pipeline — Tests

**Files:**
- Modify: `test/behind_the_weather_web/controllers/twilio_controller_test.exs`

**Step 1: Read the existing controller test file**

Read `test/behind_the_weather_web/controllers/twilio_controller_test.exs` to understand the current test patterns and decide where to add cache-related tests.

Note: The controller tests may use Mox or direct HTTP testing. Adapt the test approach to whatever pattern is already in place. The cache integration is in a private function (`generate_and_redirect`), so it may be easier to test the cache behavior through `ForecastCache` unit tests (already done in Task 1) rather than adding controller-level integration tests.

If the existing tests mock external APIs (Weather, Script, Voice), add a test that:
1. Calls the pipeline for a location
2. Calls again for the same location
3. Asserts the second call is faster or that the mock was only called once

If the tests are too tightly coupled to Twilio webhooks to easily test this, skip adding controller tests — the ForecastCache unit tests from Task 1 cover the caching behavior, and the integration in Task 5 is straightforward enough.

**Step 2: Commit if tests were added**

```bash
git add test/behind_the_weather_web/controllers/twilio_controller_test.exs
git commit -m "test: add cache integration tests for forecast pipeline"
```

---

### Task 5: Integrate Cache into Pipeline — Implementation

**Files:**
- Modify: `lib/behind_the_weather_web/controllers/twilio_controller.ex:145-160`

**Step 1: Add ForecastCache alias**

Add to the alias block at the top of `twilio_controller.ex` (after the `LocationResolver` alias on line 12):

```elixir
  alias BehindTheWeather.ForecastCache
```

**Step 2: Modify `generate_and_redirect/3`**

Replace the existing `generate_and_redirect/3` function (lines 145-160) with:

```elixir
  defp generate_and_redirect(call_sid, location, host) do
    audio_data =
      case ForecastCache.get(location.lat, location.lon) do
        {:ok, cached_audio} ->
          Logger.info("Forecast cache hit for #{location.city}, #{location.state}")
          {:ok, cached_audio}

        :miss ->
          with {:ok, weather} <- Weather.fetch(location.lat, location.lon),
               {:ok, script_text} <- Script.generate(location, weather),
               {:ok, audio} <- Voice.synthesize(script_text) do
            ForecastCache.put(location.lat, location.lon, audio)
            {:ok, audio}
          end
      end

    case audio_data do
      {:ok, audio} ->
        {:ok, audio_id} = AudioStore.store(audio)
        PendingForecasts.store(call_sid, audio_id)
        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")

      {:error, reason} ->
        Logger.warning(
          "Forecast generation failed for #{location.city}, #{location.state}: #{inspect(reason)}"
        )

        redirect_call(call_sid, "#{host}/webhooks/twilio/forecast")
    end
  end
```

Key details:
- Cache check happens first. On hit, skip Weather/Script/Voice entirely.
- On miss, run the normal pipeline, then `put` result into cache before continuing.
- `AudioStore.store` is still called every time (even on cache hit) because each call needs its own `audio_id` that gets deleted after Twilio fetches it. The `ForecastCache` holds the reusable MP3 data; `AudioStore` holds per-call references.

**Step 3: Run full test suite**

Run: `mix test`
Expected: All tests pass

**Step 4: Commit**

```bash
git add lib/behind_the_weather_web/controllers/twilio_controller.ex
git commit -m "feat: integrate ForecastCache into forecast pipeline"
```

---

### Task 6: Manual Smoke Test

**Step 1: Verify the app compiles and starts**

Run: `mix compile --warnings-as-errors`
Expected: No warnings, no errors

**Step 2: Build Docker image**

Run: `docker build -t behind_the_weather .`
Expected: Successful build

**Step 3: Verify server starts in Docker**

Run: `docker run --rm -e SECRET_KEY_BASE="$(openssl rand -hex 64)" behind_the_weather /app/bin/server`
Expected: Server starts without errors. Ctrl+C to stop.

**Step 4: Commit nothing (verification only)**
