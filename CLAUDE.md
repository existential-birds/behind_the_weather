# Behind The Weather - Claude Code Notes

## Deployment

- Deployed on Fly.io (`behind-the-weather` app, IAD region)
- Always test Docker builds locally before deploying:
  - `docker build -t behind_the_weather .` (native build)
  - `docker build --platform linux/amd64 -t behind_the_weather_amd64 .` (Fly.io target platform)
  - Test the server starts: `docker run --rm -e SECRET_KEY_BASE="$(openssl rand -hex 64)" behind_the_weather /app/bin/server`
- OTP version in Dockerfile must be compatible with the Debian version. Check hexpm/elixir Docker Hub tags for valid combinations.

## Conventions

- **Commits**: Conventional Commits format (feat, fix, docs, refactor, test, chore)
- **Versioning**: Semantic versioning in `mix.exs` (`version` field)
- **Release notes**: Keep a Changelog format in CHANGELOG.md

## Release Process

1. **Update CHANGELOG.md** - Add new version section with changes (Keep a Changelog format)
2. **Bump version** - Update `version` in `mix.exs` (semver)
3. **Commit** - `chore(release): bump version to X.Y.Z`
4. **Push** - `git push origin main`
5. **Tag** - `git tag -a vX.Y.Z -m "Release vX.Y.Z - Summary"` and `git push origin vX.Y.Z`
6. **Release** - `gh release create vX.Y.Z --title "vX.Y.Z" --notes "..."`

Version bumping:
- **Patch** (x.y.Z): Bug fixes, documentation
- **Minor** (x.Y.0): New features, new API endpoints
- **Major** (X.0.0): Breaking changes
