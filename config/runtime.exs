import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/behind_the_weather start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :behind_the_weather, BehindTheWeatherWeb.Endpoint, server: true
end

config :behind_the_weather, BehindTheWeatherWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4777"))]

parse_float = fn
  nil -> nil
  str -> String.to_float(str)
end

voice_provider =
  case System.get_env("VOICE_PROVIDER", "elevenlabs") do
    "fish_audio" -> BehindTheWeather.Voice.FishAudio
    _ -> BehindTheWeather.Voice.ElevenLabs
  end

config :behind_the_weather,
  voice_provider: voice_provider,
  openrouter_api_key: System.get_env("OPENROUTER_API_KEY"),
  elevenlabs_api_key: System.get_env("ELEVENLABS_API_KEY"),
  elevenlabs_voice_id: System.get_env("ELEVENLABS_VOICE_ID"),
  fish_audio_api_key: System.get_env("FISH_AUDIO_API_KEY"),
  fish_audio_model_id: System.get_env("FISH_AUDIO_MODEL_ID"),
  fish_audio_reference_id: System.get_env("FISH_AUDIO_REFERENCE_ID"),
  twilio_account_sid: System.get_env("TWILIO_ACCOUNT_SID"),
  twilio_auth_token:
    System.get_env("TWILIO_AUTH_TOKEN") ||
      Application.get_env(:behind_the_weather, :twilio_auth_token)

if temp = parse_float.(System.get_env("FISH_AUDIO_TEMPERATURE")) do
  config :behind_the_weather, fish_audio_temperature: temp
end

if top_p = parse_float.(System.get_env("FISH_AUDIO_TOP_P")) do
  config :behind_the_weather, fish_audio_top_p: top_p
end

if config_env() == :prod do
  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "behind-the-weather.fly.dev"

  config :behind_the_weather, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :behind_the_weather, BehindTheWeatherWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :behind_the_weather, BehindTheWeatherWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :behind_the_weather, BehindTheWeatherWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
