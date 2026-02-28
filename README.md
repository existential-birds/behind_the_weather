
<img width="1376" height="768" alt="Behind the Weather" src="https://github.com/user-attachments/assets/5aa40b15-650d-41a5-9e2f-f7641bf499b3" />

Phone-based weather report service narrated in the style of VH1's "Behind the Music." Call in, punch in your zip code, and get a dramatic forecast delivered like the greatest story ever told.

## How It Works

1. You dial the Twilio phone number
2. Enter your 5-digit zip code on the keypad
3. The app geocodes your zip, fetches your forecast from the National Weather Service, generates a dramatic narrator script, and renders it as speech
4. You hear your weather report in full "Behind the Music" glory

## Stack

| Component | Technology |
|-----------|------------|
| Runtime | Elixir / Phoenix |
| Telephony | Twilio (webhooks + TwiML) |
| Weather data | NWS API (api.weather.gov) |
| Geocoding | Bundled zip code database (ETS) |
| Script generation | OpenRouter API (MiniMax M2.5) |
| Text-to-speech | ElevenLabs API |
| HTTP client | Req |

## Setup

### Prerequisites

- Elixir 1.15+
- Erlang/OTP 26+

### Install and run

```bash
mix setup
mix phx.server
```

The server starts at `localhost:4000`.

### Environment variables

Set these before running in development or production:

| Variable | Description |
|----------|-------------|
| `OPENROUTER_API_KEY` | OpenRouter API key for script generation |
| `ELEVENLABS_API_KEY` | ElevenLabs API key for text-to-speech |
| `ELEVENLABS_VOICE_ID` | ElevenLabs voice ID for the narrator |
| `TWILIO_ACCOUNT_SID` | Twilio account SID |
| `TWILIO_AUTH_TOKEN` | Twilio auth token |

### Local call testing

Use [ngrok](https://ngrok.com) to expose your local server, then point your Twilio phone number's voice webhook to `https://YOUR_NGROK_URL/webhooks/twilio/voice`.

## Architecture

```
Caller → Twilio → POST /webhooks/twilio/voice
                      ↓
                  TwiML: welcome + <Gather> zip code
                      ↓
               POST /webhooks/twilio/gather
                      ↓
              ┌───────────────────────┐
              │  Processing Pipeline  │
              │                       │
              │  Zip → Geocoder (ETS) │
              │  Lat/Lon → NWS API    │
              │  Forecast → OpenRouter │
              │  Script → ElevenLabs  │
              └───────────┬───────────┘
                          ↓
                  TwiML: <Play> MP3 + <Hangup>
```

### Modules

- **`BehindTheWeather.Geocoder`** — Zip code to lat/lon lookup via ETS table loaded from bundled CSV
- **`BehindTheWeather.Weather`** — NWS API client and forecast parsing
- **`BehindTheWeather.Script`** — OpenRouter client; generates the narrator script
- **`BehindTheWeather.Voice`** — ElevenLabs client; converts script to MP3
- **`BehindTheWeather.AudioStore`** — Temporary MP3 storage with automatic cleanup

## Error Handling

- **Invalid zip code** — Re-prompts the caller
- **NWS API failure** — "Temporarily unavailable" message + hangup
- **Script or voice generation failure** — Falls back to Twilio `<Say>` with a plain weather summary
- **15-second timeout** — If the pipeline takes too long, serves the fallback
