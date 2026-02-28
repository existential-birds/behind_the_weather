# Voice Input for Zip Code / Location

## Problem

Callers currently enter their zip code via keypad (DTMF) only. We want to accept spoken input to reduce friction and enable richer interactions in the future.

## Approach: Twilio STT + Two-Tier Processing

Use Twilio's built-in speech recognition (`<Gather input="dtmf speech">`) to transcribe caller speech, then resolve the transcription to a location using a two-tier strategy.

### Tier 1: Direct Zip Parsing (No LLM)

Strip non-digit characters from Twilio's `SpeechResult`. If the result is exactly 5 digits, look it up in the existing zip code CSV via `Geocoder`.

Handles: "90210", "nine oh two one oh" (Twilio transcribes digit words to numerals).

### Tier 2: LLM Location Resolution (Fallback)

If Tier 1 doesn't yield a valid zip, send the transcription to OpenRouter (MiniMax M2.5) with a prompt asking for latitude and longitude as JSON. Use lat/lon directly with the NWS Weather API, bypassing the zip CSV entirely.

Handles: "Portland Oregon", "Brooklyn", "what's the weather in Austin".

### DTMF Fallback

The `<Gather>` verb accepts both DTMF and speech simultaneously. If the caller presses 5 digits, the existing flow handles it unchanged.

## Call Flow

```
Caller dials in
  -> Updated welcome prompt: "say or enter your zip code"
  -> <Gather input="dtmf speech" numDigits="5" speechTimeout="auto">
  -> Gather webhook receives request
     |
     +-- Digits param present (DTMF)
     |     -> Existing flow: geocoder lookup -> weather pipeline
     |
     +-- SpeechResult param present (speech)
           -> Tier 1: parse digits from transcription
           |    -> 5 digits found and valid zip? -> weather pipeline
           |
           -> Tier 2: send text to LLM for lat/lon
           |    -> Valid lat/lon? -> weather pipeline (skip geocoder)
           |
           -> Neither works -> play invalid_zip.mp3, redirect to retry
```

## Code Changes

### Modified Files

- `twilio_controller.ex`: Update `<Gather>` params in `voice/2`. Branch `gather/2` on `Digits` vs `SpeechResult`. Add Tier 1 digit parsing. Route Tier 2 results (lat/lon) into weather pipeline directly.

### New Files

- `lib/behind_the_weather/location_resolver.ex`: Two-tier resolution module. Tier 1 parses digits, Tier 2 calls OpenRouter for lat/lon extraction. Returns `{:ok, %{lat, lon, city, state}}` or `{:error, reason}`.

### Updated Audio

- New `welcome.mp3` with updated prompt text ("say or enter your zip code").

### Unchanged

- `geocoder.ex`, `weather.ex`, `script.ex`, `voice.ex`, `audio_store.ex`, `pending_forecasts.ex` -- all unchanged.

## Error Handling

- Tier 1 zip not in CSV -> fall through to Tier 2
- Tier 2 LLM returns invalid JSON or unreasonable coordinates -> invalid input flow
- Tier 2 LLM API failure -> invalid input flow, prompt retry
- No speech detected -> existing `no_input.mp3` flow

## Model Choice

Reuse existing OpenRouter + MiniMax M2.5 configuration. No new API keys or services needed for the LLM step.
