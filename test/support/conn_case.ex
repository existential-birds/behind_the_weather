defmodule BehindTheWeatherWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use BehindTheWeatherWeb.ConnCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint BehindTheWeatherWeb.Endpoint

      use BehindTheWeatherWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import BehindTheWeatherWeb.ConnCase
    end
  end

  @test_auth_token "test_auth_token_12345"

  setup _tags do
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  @doc "Signs a conn for Twilio webhook requests so the signature plug accepts them."
  def sign_twilio(conn, path, params \\ %{}) do
    url = "http://www.example.com#{path}"

    data_string =
      params
      |> Enum.sort_by(fn {key, _} -> key end)
      |> Enum.reduce(url, fn {key, val}, acc -> acc <> key <> to_string(val) end)

    signature =
      :crypto.mac(:hmac, :sha, @test_auth_token, data_string)
      |> Base.encode64()

    Plug.Conn.put_req_header(conn, "x-twilio-signature", signature)
  end
end
