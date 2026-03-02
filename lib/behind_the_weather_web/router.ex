defmodule BehindTheWeatherWeb.Router do
  use BehindTheWeatherWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :webhook do
    plug :accepts, ["json", "xml", "html"]
    plug BehindTheWeatherWeb.Plugs.TwilioSignature
  end

  scope "/webhooks/twilio", BehindTheWeatherWeb do
    pipe_through :webhook
    post "/voice", TwilioController, :voice
    post "/gather", TwilioController, :gather
    post "/forecast", TwilioController, :forecast
  end

  scope "/audio", BehindTheWeatherWeb do
    get "/:id", AudioController, :show
  end
end
