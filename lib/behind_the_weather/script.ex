defmodule BehindTheWeather.Script do
  @moduledoc false
  @openrouter_url "https://openrouter.ai/api/v1/chat/completions"
  @model "minimax/minimax-m2.5"

  def generate(location, weather) do
    prompt = build_prompt(location, weather)
    api_key = Application.fetch_env!(:behind_the_weather, :openrouter_api_key)
    body = %{model: @model, messages: [%{role: "user", content: prompt}]}

    case Req.post(@openrouter_url,
           json: body,
           headers: [
             {"authorization", "Bearer #{api_key}"},
             {"content-type", "application/json"}
           ],
           receive_timeout: 10_000
         ) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}} | _]}}} ->
        {:ok, content}

      {:ok, %{status: status, body: body}} ->
        {:error, {:openrouter_error, status, body}}

      {:error, reason} ->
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
