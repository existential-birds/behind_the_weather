defmodule BehindTheWeather.Voice.Provider do
  @moduledoc false

  @callback synthesize(text :: String.t(), opts :: keyword()) ::
              {:ok, binary()} | {:error, term()}
end
