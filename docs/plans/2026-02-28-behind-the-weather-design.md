# Behind the Weather — Design

Phone-based weather report service narrated in the style of VH1's "Behind the Music."

## Stack

- **Runtime:** Elixir/Phoenix
- **Telephony:** Twilio (webhooks + TwiML)
- **Weather data:** NWS API (api.weather.gov) — free, no API key
- **Geocoding:** Bundled static zip code → lat/lon database (ETS table)
- **Script generation:** OpenRouter API with MiniMax M2.5
- **Text-to-speech:** ElevenLabs API
- **Hosting:** Fly.io (single machine)

## Call Flow

1. Caller dials Twilio number → webhook hits `POST /webhooks/twilio/voice`
2. App responds with TwiML: welcome message + `<Gather numDigits="5">` for zip code
3. Caller enters zip → Twilio POSTs to `/webhooks/twilio/gather`
4. App responds with "preparing your forecast" message + redirect
5. Processing pipeline:
   - Zip → lat/lon (bundled geocoder)
   - lat/lon → NWS points API → forecast URL
   - Forecast URL → weather data
   - Weather data → OpenRouter/MiniMax → narrator script (~120 words)
   - Script → ElevenLabs → MP3 audio
6. App responds with `<Play>` (audio) + farewell `<Say>` + `<Hangup>`

## Components

- **`BehindTheWeather.Twilio`** — Controller for Twilio webhooks, TwiML generation
- **`BehindTheWeather.Weather`** — NWS API client, response parsing
- **`BehindTheWeather.Geocoder`** — Static zip → lat/lon lookup via ETS
- **`BehindTheWeather.Script`** — OpenRouter API client, narrator prompt
- **`BehindTheWeather.Voice`** — ElevenLabs API client, audio generation
- **`BehindTheWeather.AudioStore`** — Temp storage for generated MP3s, cleanup after playback

## Key Dependencies

- `req` — HTTP client
- `phoenix` — Web framework
- No database

## Narrator Prompt

> You are the narrator from VH1's "Behind the Music." Deliver a dramatic, compelling weather report for {city}, {state}. Use the signature storytelling style — building tension, dramatic pauses, emotional stakes. Make the weather sound like the greatest story ever told. Keep it under 45 seconds when read aloud (~120 words). End with a warm sign-off.

## Error Handling

- Invalid zip → re-prompt with `<Say>` + `<Redirect>` to gather
- NWS API failure → `<Say>` "temporarily unavailable" + `<Hangup>`
- OpenRouter/ElevenLabs failure → fallback to Twilio `<Say>` with plain weather summary
- 15-second timeout on generation pipeline; exceed → serve fallback

## DTMF Input

Caller enters 5-digit zip on keypad followed by pound sign.

## Testing

- Unit tests: geocoder, NWS parsing, TwiML generation
- Integration tests: mocked HTTP responses, full pipeline → valid TwiML
- Manual: ngrok + local Phoenix for live call testing during development

## Environment Variables

- `OPENROUTER_API_KEY`
- `ELEVENLABS_API_KEY`
- `TWILIO_ACCOUNT_SID`
- `TWILIO_AUTH_TOKEN`
