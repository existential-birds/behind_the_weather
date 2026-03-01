defmodule BehindTheWeatherWeb.Router do
  use BehindTheWeatherWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {BehindTheWeatherWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :webhook do
    plug :accepts, ["json", "xml", "html"]
    plug BehindTheWeatherWeb.Plugs.TwilioSignature
  end

  scope "/", BehindTheWeatherWeb do
    pipe_through :browser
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

  # Other scopes may use custom stacks.
  # scope "/api", BehindTheWeatherWeb do
  #   pipe_through :api
  # end
end
