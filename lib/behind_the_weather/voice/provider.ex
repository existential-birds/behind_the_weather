defmodule BehindTheWeather.Voice.Provider do
  @moduledoc false

  @callback synthesize(text :: String.t()) :: {:ok, binary()} | {:error, term()}
end
