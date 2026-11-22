defmodule Calendex.Booking.TokenTest do
  use ExUnit.Case, async: true

  alias Calendex.Booking.Token

  test "generates 256 random bits, urlsafe, 43 characters (.:V9)" do
    token = Token.generate()
    assert token =~ ~r/\A[A-Za-z0-9_-]{43}\z/
    refute token == Token.generate()
  end

  test "digests as hex SHA-256" do
    assert Token.digest("abc") ==
             "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  end

  test "seals a token so only unseal opens it" do
    sealed = Token.seal("raw-token")
    refute sealed =~ "raw-token"
    assert Token.unseal(sealed) == "raw-token"
  end

  test "unseals nothing forged or missing" do
    assert Token.unseal("forged") == nil
    assert Token.unseal(nil) == nil
  end
end
