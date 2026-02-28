defmodule BehindTheWeather.AudioStoreTest do
  use ExUnit.Case, async: true
  alias BehindTheWeather.AudioStore

  describe "store/1 and get/1" do
    test "stores audio data and retrieves it by id" do
      audio_data = <<0xFF, 0xFB, 0x90, 0x00>>
      {:ok, id} = AudioStore.store(audio_data)
      assert is_binary(id)
      assert {:ok, ^audio_data} = AudioStore.get(id)
    end

    test "returns error for unknown id" do
      assert {:error, :not_found} = AudioStore.get("nonexistent")
    end
  end

  describe "delete/1" do
    test "removes stored audio" do
      {:ok, id} = AudioStore.store(<<1, 2, 3>>)
      :ok = AudioStore.delete(id)
      assert {:error, :not_found} = AudioStore.get(id)
    end
  end
end
