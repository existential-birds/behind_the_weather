# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-02-28

### Added

- Weather forecast phone calls with AI-generated scripts via OpenRouter
- Natural text-to-speech using ElevenLabs voice synthesis
- Twilio webhook controller with TwiML response generation
- Speech input support with two-tier location resolution (zip code and city/state)
- Hold music during forecast generation with pre-generated ElevenLabs audio
- ETS-backed audio store with TTL cleanup for temporary audio files
- NWS (National Weather Service) API client for forecast data
- Fly.io deployment with GitHub Actions CI/CD
- Request timeouts on all external API calls
- XML escaping for safe TwiML output
