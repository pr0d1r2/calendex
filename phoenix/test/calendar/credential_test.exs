defmodule Calendex.Calendar.CredentialTest do
  use Calendex.DataCase, async: true

  import Calendex.Calendar.Factory

  alias Calendex.Calendar.Credential
  alias Calendex.Calendar.Google

  @now ~U[2026-01-05 08:00:00.000000Z]

  defp token, do: Google.json("token")

  test "requires all three tokens fields" do
    changeset = Credential.changeset(%Credential{}, %{})

    assert errors_on(changeset) == %{
             refresh_token: ["can't be blank"],
             access_token: ["can't be blank"],
             expires_at: ["can't be blank"]
           }
  end

  test "stores the refresh token encrypted at rest (.:V10)" do
    insert(:calendar_credential, refresh_token: "1//secret")
    %{rows: [[raw]]} = Repo.query!("SELECT refresh_token FROM calendar_credentials")
    refute raw =~ "1//secret"
    assert Credential.current().refresh_token == "1//secret"
  end

  describe "current/0 and exists?/0" do
    test "are nil and false while disconnected" do
      assert {Credential.current(), Credential.exists?()} == {nil, false}
    end

    test "are the stored credential and true" do
      credential = insert(:calendar_credential)
      assert {Credential.current().id, Credential.exists?()} == {credential.id, true}
    end
  end

  describe "store/2" do
    test "keeps the tokens of a code exchange, expiring after expires_in" do
      {:ok, stored} = Credential.store(token(), @now)

      assert {stored.refresh_token, stored.access_token, stored.expires_at} ==
               {"1//fake-refresh-token", "ya29.fake-access-token", DateTime.add(@now, 3599)}
    end

    test "replaces an earlier credential, so one row remains" do
      insert(:calendar_credential, access_token: "old")
      Credential.store(token(), @now)
      query = from(c in Credential, select: c.access_token)
      assert Repo.all(query) == ["ya29.fake-access-token"]
    end

    # Two stores in flight each deleted nothing the other had committed,
    # then both inserted: two rows, and `current/0` raised on every call
    # after (phoenix/lib/calendar B4). The table holds one row at most.
    test "never leaves a second row: the table refuses one (.:V10)" do
      insert(:calendar_credential)
      assert_raise Ecto.ConstraintError, fn -> insert(:calendar_credential) end
    end

    test "keeps the one row's id when it replaces it" do
      %{id: id} = insert(:calendar_credential, access_token: "old")
      assert {:ok, %Credential{id: ^id}} = Credential.store(token(), @now)
      assert Credential.current().access_token == "ya29.fake-access-token"
    end

    test "stores nothing and keeps the old row without a refresh token" do
      insert(:calendar_credential, access_token: "old")
      token = Map.delete(token(), "refresh_token")
      assert {:error, _changeset} = Credential.store(token, @now)
      assert Credential.current().access_token == "old"
    end

    test "stores nothing without a numeric expires_in" do
      assert {:error, _changeset} = Credential.store(%{token() | "expires_in" => "soon"}, @now)
    end
  end

  describe "renew/3" do
    setup do
      %{credential: insert(:calendar_credential, access_token: "expired", refresh_token: "kept")}
    end

    test "takes the new access token and expiry", %{credential: credential} do
      {:ok, renewed} = Credential.renew(credential, token(), @now)

      assert {renewed.access_token, renewed.expires_at} ==
               {"ya29.fake-access-token", DateTime.add(@now, 3599)}
    end

    test "takes a new refresh token when Google sends one", %{credential: credential} do
      Credential.renew(credential, token(), @now)
      assert Credential.current().refresh_token == "1//fake-refresh-token"
    end

    test "keeps the refresh token when Google sends none", %{credential: credential} do
      Credential.renew(credential, Map.delete(token(), "refresh_token"), @now)
      assert Credential.current().refresh_token == "kept"
    end

    # The owner disconnected while a call refreshed: an error, not a raise.
    test "is an error once the credential is gone", %{credential: credential} do
      Credential.delete_all()
      assert {:error, changeset} = Credential.renew(credential, token(), @now)
      assert errors_on(changeset) == %{id: ["is gone"]}
    end
  end

  test "delete_all/0 forgets every credential" do
    insert(:calendar_credential)
    assert {Credential.delete_all(), Credential.exists?()} == {:ok, false}
  end

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, _opts} -> message end)
  end
end
