# Location-Based Forecast Caching

## Problem

Every phone call triggers fresh calls to OpenRouter (LLM script generation) and ElevenLabs (TTS synthesis) even when the same location was requested recently. ElevenLabs TTS is the highest per-call cost.

## Decision

Add an in-memory ETS cache of the final MP3 audio keyed by normalized location coordinates. On a cache hit, skip the entire Weather + Script + Voice pipeline.

## Design

### ForecastCache Module

A new `BehindTheWeather.ForecastCache` GenServer manages an ETS table following the same pattern as `AudioStore` and `PendingForecasts`.

- **Cache key:** `{round(lat, 2), round(lon, 2)}` — groups locations within ~1.1km
- **Cache value:** `{audio_binary, inserted_at}`
- **TTL:** 1 hour
- **Cleanup:** Every 5 minutes, purge expired entries
- **API:** `get(lat, lon)`, `put(lat, lon, audio_binary)`

### Pipeline Change

The background task in `TwilioController.generate_and_redirect/3` wraps the existing pipeline:

```
Location → ForecastCache.get(lat, lon)
  ├─ HIT  → AudioStore (skip Weather + Script + Voice)
  └─ MISS → Weather.fetch → Script.generate → Voice.synthesize
            → ForecastCache.put(lat, lon, audio)
            → AudioStore
```

### Supervision

Add `ForecastCache` to the application supervision tree alongside existing GenServers.

### Error Handling

Cache miss or ETS error falls through to the normal pipeline. No degradation of existing behavior.

### Memory

Each MP3 is ~100-200KB. With 1-hour TTL and realistic call volumes, memory usage stays well bounded (<100MB even with 500 unique locations).

## Alternatives Considered

1. **Disk-based cache** — Rejected. Fly.io volumes are ephemeral, so no benefit over ETS. Added complexity for disk I/O and file cleanup.
2. **Multi-layer cache** (weather, script, audio separately) — Rejected. Over-engineered. Caching the final audio skips the entire upstream pipeline, making granular caching unnecessary.
