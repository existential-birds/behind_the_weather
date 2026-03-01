defmodule BehindTheWeather.ForecastCacheTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.ForecastCache

  describe "put/3 and get/2" do
    test "stores and retrieves audio by lat/lon" do
      audio = <<0xFF, 0xFB, 0x90, 0x00>>
      :ok = ForecastCache.put(40.7128, -74.0060, audio)
      assert {:ok, ^audio} = ForecastCache.get(40.7128, -74.0060)
    end

    test "returns :miss for unknown location" do
      assert :miss = ForecastCache.get(0.0, 0.0)
    end

    test "rounds coordinates to 2 decimal places for cache key" do
      audio = <<1, 2, 3>>
      :ok = ForecastCache.put(40.7128, -74.0060, audio)
      # 40.71 and -74.01 round same as 40.7128 and -74.0060
      assert {:ok, ^audio} = ForecastCache.get(40.7149, -74.0088)
    end

    test "different rounded coordinates are separate entries" do
      audio_a = <<1, 2, 3>>
      audio_b = <<4, 5, 6>>
      :ok = ForecastCache.put(40.71, -74.00, audio_a)
      :ok = ForecastCache.put(41.88, -87.63, audio_b)
      assert {:ok, ^audio_a} = ForecastCache.get(40.71, -74.00)
      assert {:ok, ^audio_b} = ForecastCache.get(41.88, -87.63)
    end

    test "returns :miss for expired entries" do
      key = {40.0, -74.0}
      expired = System.monotonic_time(:millisecond) - 1000
      :ets.insert(:forecast_cache, {key, <<1, 2, 3>>, expired})
      assert :miss = ForecastCache.get(40.0, -74.0)
    end
  end
end
