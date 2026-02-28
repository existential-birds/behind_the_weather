# Behind The Weather - Claude Code Notes

## Deployment

- Deployed on Fly.io (`behind-the-weather` app, IAD region)
- Always test Docker builds locally before deploying:
  - `docker build -t behind_the_weather .` (native build)
  - `docker build --platform linux/amd64 -t behind_the_weather_amd64 .` (Fly.io target platform)
  - Test the server starts: `docker run --rm -e SECRET_KEY_BASE="$(openssl rand -hex 64)" behind_the_weather /app/bin/server`
- OTP version in Dockerfile must be compatible with the Debian version. Check hexpm/elixir Docker Hub tags for valid combinations.
