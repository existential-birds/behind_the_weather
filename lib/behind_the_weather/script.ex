defmodule BehindTheWeather.Script do
  @moduledoc false
  @default_openrouter_url "https://openrouter.ai/api/v1/chat/completions"
  @model "minimax/minimax-m2.5"

  require Logger

  defp openrouter_url,
    do: Application.get_env(:behind_the_weather, :openrouter_url, @default_openrouter_url)

  def generate(location, weather) do
    prompt = build_prompt(location, weather)
    api_key = Application.fetch_env!(:behind_the_weather, :openrouter_api_key)
    body = %{model: @model, messages: [%{role: "user", content: prompt}]}

    Logger.info("Script.generate: requesting script for #{location.city}, #{location.state}")

    case Req.post(openrouter_url(),
           json: body,
           headers: [
             {"authorization", "Bearer #{api_key}"},
             {"http-referer", "https://github.com/existential-birds/behind_the_weather"},
             {"x-title", "Behind the Weather"}
           ],
           receive_timeout: 30_000
         ) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}} | _]}}} ->
        Logger.info("Script.generate: success (#{byte_size(content)} bytes)")
        {:ok, content}

      {:ok, %{status: 200, body: resp_body}} ->
        Logger.error("Script.generate: 200 but unexpected body structure: #{inspect(resp_body)}")
        {:error, {:openrouter_error, 200, resp_body}}

      {:ok, %{status: status, body: resp_body}} ->
        Logger.error("Script.generate: OpenRouter returned #{status}: #{inspect(resp_body)}")
        {:error, {:openrouter_error, status, resp_body}}

      {:error, reason} ->
        Logger.error("Script.generate: request failed: #{inspect(reason)}")
        {:error, reason}
    end
  end

  def build_prompt(location, weather) do
    current = weather.current

    upcoming_text =
      weather.upcoming
      |> Enum.take(3)
      |> Enum.map(fn p ->
        "#{p.name}: #{p.temperature}\u00B0#{p.temperature_unit}, #{p.short_forecast}"
      end)
      |> Enum.join("; ")

    """
    You are the narrator from VH1's "Behind the Music." Deliver a dramatic, \
    compelling weather report for #{location.city}, #{location.state}.

    Current conditions (#{current.name}): #{current.temperature}\u00B0#{current.temperature_unit}, \
    #{current.short_forecast}. Wind #{current.wind_speed} #{current.wind_direction}. \
    #{current.detailed_forecast}

    Coming up: #{upcoming_text}

    Use the signature storytelling style — building tension, dramatic pauses, emotional stakes. \
    Make the weather sound like the greatest story ever told. \
    Keep it under 45 seconds when read aloud (approximately 120 words). \
    Do NOT include any sign-off or closing line — one will be added separately. \
    Output ONLY the narration script, no stage directions or annotations.
    """
  end
end
