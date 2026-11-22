defmodule Calendex.Calendar.EncryptedTest do
  use ExUnit.Case, async: true

  alias Calendex.Calendar.Encrypted

  test "is stored as a string column" do
    assert Encrypted.type() == :string
  end

  test "casts strings only" do
    assert {Encrypted.cast("1//r"), Encrypted.cast(1)} == {{:ok, "1//r"}, :error}
  end

  test "dumps ciphertext that does not hold the plain text (.:V10)" do
    {:ok, ciphertext} = Encrypted.dump("1//secret")
    refute ciphertext =~ "1//secret"
  end

  test "dumps a fresh ciphertext each time" do
    assert Encrypted.dump("1//r") != Encrypted.dump("1//r")
  end

  test "loads what it dumped" do
    {:ok, ciphertext} = Encrypted.dump("1//secret")
    assert Encrypted.load(ciphertext) == {:ok, "1//secret"}
  end

  test "refuses a tampered or foreign ciphertext" do
    assert Encrypted.load("XCP.tampered") == :error
  end

  test "refuses values that are not strings" do
    assert {Encrypted.dump(nil), Encrypted.load(nil)} == {:error, :error}
  end
end
