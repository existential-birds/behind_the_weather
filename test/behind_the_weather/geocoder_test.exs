defmodule BehindTheWeather.GeocoderTest do
  use ExUnit.Case, async: true

  alias BehindTheWeather.Geocoder

  describe "lookup/1" do
    test "returns lat/lon/city/state for a valid zip code" do
      assert {:ok, result} = Geocoder.lookup("90210")
      assert result.city == "Beverly Hills"
      assert result.state == "CA"
      assert is_float(result.lat)
      assert is_float(result.lon)
    end

    test "returns error for invalid zip code" do
      assert {:error, :not_found} = Geocoder.lookup("00000")
    end

    test "returns error for non-5-digit input" do
      assert {:error, :not_found} = Geocoder.lookup("123")
      assert {:error, :not_found} = Geocoder.lookup("abcde")
    end
  end
end
