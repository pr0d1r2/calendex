defmodule Calendex.Auth.LoginTokenTest do
  use Calendex.DataCase, async: true

  alias Calendex.Auth.LoginToken

  @now ~U[2026-11-25 12:00:00.000000Z]

  defp sole, do: Repo.one!(LoginToken)

  describe "issue/1 (auth:V1, .:V9)" do
    test "hands out a URL-safe token of at least 128 random bits" do
      token = LoginToken.issue(@now)
      assert byte_size(Base.url_decode64!(token, padding: false)) * 8 >= 128
    end

    test "stores only the SHA-256 of the token" do
      token = LoginToken.issue(@now)
      digest = :crypto.hash(:sha256, token)
      assert sole().token_sha256 == Base.encode16(digest, case: :lower)
    end

    test "never stores the token itself" do
      token = LoginToken.issue(@now)
      query = from(t in LoginToken, where: t.token_sha256 == ^token)
      refute Repo.exists?(query)
    end

    test "expires 15 minutes after issue" do
      LoginToken.issue(@now)
      assert sole().expires_at == DateTime.add(@now, 15, :minute)
    end

    test "hands out a different token each time" do
      tokens = for _n <- 1..3, do: LoginToken.issue(@now)
      assert length(Enum.uniq(tokens)) == 3
    end

    test "issues at the current time by default" do
      LoginToken.issue()
      assert DateTime.diff(sole().expires_at, DateTime.utc_now(), :second) in 890..900
    end
  end

  describe "redeem/2 (auth:V1, .:V9)" do
    setup do
      %{token: LoginToken.issue(@now)}
    end

    test "is true for a fresh token", %{token: token} do
      assert LoginToken.redeem(token, @now)
    end

    test "marks the token used", %{token: token} do
      LoginToken.redeem(token, @now)
      assert sole().used_at == @now
    end

    test "is single use", %{token: token} do
      LoginToken.redeem(token, @now)
      refute LoginToken.redeem(token, @now)
    end

    test "is false 15 minutes after issue", %{token: token} do
      refute LoginToken.redeem(token, DateTime.add(@now, 15, :minute))
    end

    test "is true a moment before 15 minutes", %{token: token} do
      assert LoginToken.redeem(token, DateTime.add(@now, 15 * 60_000_000 - 1, :microsecond))
    end

    test "is false for an unknown token" do
      refute LoginToken.redeem("nope", @now)
    end

    test "redeems at the current time by default" do
      fresh = LoginToken.issue()
      assert LoginToken.redeem(fresh)
    end
  end

  test "digest/1 is the lowercase hex SHA-256" do
    assert LoginToken.digest("abc") ==
             "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
  end
end
