defmodule BehindTheWeather.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      BehindTheWeatherWeb.Telemetry,
      {BehindTheWeather.Geocoder, []},
      {BehindTheWeather.AudioStore, []},
      {BehindTheWeather.PendingForecasts, []},
      {BehindTheWeather.ForecastCache, []},
      {Task.Supervisor, name: BehindTheWeather.TaskSupervisor, max_children: 20},
      {DNSCluster,
       query: Application.get_env(:behind_the_weather, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: BehindTheWeather.PubSub},
      # Start a worker by calling: BehindTheWeather.Worker.start_link(arg)
      # {BehindTheWeather.Worker, arg},
      # Start to serve requests, typically the last entry
      BehindTheWeatherWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: BehindTheWeather.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    BehindTheWeatherWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
