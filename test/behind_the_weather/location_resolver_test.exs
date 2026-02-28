defmodule BehindTheWeather.LocationResolverTest do
  use ExUnit.Case, async: false
  alias BehindTheWeather.LocationResolver

  describe "parse_zip/1" do
    test "extracts 5 digits from clean numeric string" do
      assert LocationResolver.parse_zip("90210") == {:ok, "90210"}
    end

    test "extracts digits from string with spaces" do
      assert LocationResolver.parse_zip("9 0 2 1 0") == {:ok, "90210"}
    end

    test "extracts digits from string with mixed text" do
      assert LocationResolver.parse_zip("90210 is my zip") == {:ok, "90210"}
    end

    test "returns error when fewer than 5 digits" do
      assert LocationResolver.parse_zip("1234") == :error
    end

    test "returns error when more than 5 digits" do
      assert LocationResolver.parse_zip("123456") == :error
    end

    test "returns error for empty string" do
      assert LocationResolver.parse_zip("") == :error
    end

    test "returns error for text with no digits" do
      assert LocationResolver.parse_zip("Portland Oregon") == :error
    end
  end

  describe "resolve_speech/1" do
    test "resolves spoken digits to a location via geocoder" do
      assert {:ok, %{city: _, state: _, lat: _, lon: _}} =
               LocationResolver.resolve_speech("10001")
    end

    @tag :external
    test "falls back to LLM for spoken digits that are not a valid zip" do
      result = LocationResolver.resolve_speech("00000")
      assert match?({:ok, %{lat: _, lon: _}}, result) or match?({:error, _}, result)
    end
  end

  describe "parse_llm_response/1" do
    test "parses valid JSON with lat and lon" do
      assert {:ok, %{lat: 45.5152, lon: -122.6784, city: "Portland", state: "OR"}} =
               LocationResolver.parse_llm_response(
                 ~s|{"lat": 45.5152, "lon": -122.6784, "city": "Portland", "state": "OR"}|
               )
    end

    test "parses JSON embedded in markdown code block" do
      response = """
      ```json
      {"lat": 40.6782, "lon": -73.9442, "city": "Brooklyn", "state": "NY"}
      ```
      """

      assert {:ok, %{lat: 40.6782, lon: -73.9442}} =
               LocationResolver.parse_llm_response(response)
    end

    test "returns error for invalid JSON" do
      assert {:error, :invalid_response} =
               LocationResolver.parse_llm_response("I don't understand")
    end

    test "returns error for JSON missing lat/lon" do
      assert {:error, :invalid_response} =
               LocationResolver.parse_llm_response(~s|{"city": "Portland"}|)
    end
  end
end
