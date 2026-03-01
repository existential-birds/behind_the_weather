import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :behind_the_weather, BehindTheWeatherWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "oxiLi+18SToNk9IFnh/osxccZ8ZUlJ5Gsu65dJG2fWrfJqjYZM5m0wQDKAKDs/zg",
  server: false

# Configure a test auth token so the Twilio signature plug doesn't reject requests
config :behind_the_weather, twilio_auth_token: "test_auth_token_12345"

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

config :behind_the_weather, voice_provider: BehindTheWeather.Voice.StubProvider
