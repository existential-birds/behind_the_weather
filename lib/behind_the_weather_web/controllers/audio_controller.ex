defmodule BehindTheWeatherWeb.AudioController do
  use BehindTheWeatherWeb, :controller

  alias BehindTheWeather.AudioStore

  def show(conn, %{"id" => id}) do
    case AudioStore.get(id) do
      {:ok, audio_data} ->
        AudioStore.delete(id)

        conn
        |> put_resp_content_type("audio/mpeg")
        |> send_resp(200, audio_data)

      {:error, :not_found} ->
        send_resp(conn, 404, "Not found")
    end
  end
end
