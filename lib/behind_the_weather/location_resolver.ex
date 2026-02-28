defmodule BehindTheWeather.LocationResolver do
  @moduledoc false

  alias BehindTheWeather.Geocoder

  @openrouter_url "https://openrouter.ai/api/v1/chat/completions"
  @model "minimax/minimax-m2.5"

  def parse_zip(text) when is_binary(text) do
    digits = String.replace(text, ~r/[^\d]/, "")

    case String.length(digits) do
      5 -> {:ok, digits}
      _ -> :error
    end
  end

  def resolve_speech(text) when is_binary(text) do
    case parse_zip(text) do
      {:ok, zip} ->
        case Geocoder.lookup(zip) do
          {:ok, location} -> {:ok, location}
          {:error, :not_found} -> resolve_via_llm(text)
        end

      :error ->
        resolve_via_llm(text)
    end
  end

  def parse_llm_response(text) when is_binary(text) do
    cleaned =
      case Regex.run(~r/```(?:json)?\s*\n?(.*?)\n?\s*```/s, text) do
        [_, json] -> json
        nil -> text
      end

    case Jason.decode(String.trim(cleaned)) do
      {:ok, %{"lat" => lat, "lon" => lon} = map} when is_number(lat) and is_number(lon) ->
        {:ok,
         %{
           lat: lat,
           lon: lon,
           city: Map.get(map, "city", "Unknown"),
           state: Map.get(map, "state", "")
         }}

      _ ->
        {:error, :invalid_response}
    end
  end

  defp resolve_via_llm(text) do
    api_key = Application.fetch_env!(:behind_the_weather, :openrouter_api_key)

    body = %{
      model: @model,
      messages: [
        %{
          role: "user",
          content: """
          A phone caller said: "#{text}"

          They are requesting a weather forecast for a US location. \
          Determine the location they mean and return JSON with these fields:
          {"lat": <number>, "lon": <number>, "city": "<name>", "state": "<2-letter code>"}

          Return ONLY the JSON object, nothing else.
          """
        }
      ]
    }

    case Req.post(@openrouter_url,
           json: body,
           headers: [
             {"authorization", "Bearer #{api_key}"},
             {"content-type", "application/json"}
           ],
           receive_timeout: 10_000
         ) do
      {:ok, %{status: 200, body: %{"choices" => [%{"message" => %{"content" => content}} | _]}}} ->
        parse_llm_response(content)

      {:ok, %{status: status, body: resp_body}} ->
        {:error, {:openrouter_error, status, resp_body}}

      {:error, reason} ->
        {:error, reason}
    end
  end
end
