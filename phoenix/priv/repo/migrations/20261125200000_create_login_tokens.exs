defmodule Calendex.Repo.Migrations.CreateLoginTokens do
  @moduledoc """
  Magic-link tokens of the auth node (auth §I, .:V9): only the SHA-256 of
  the token is stored; a token is good once, until it expires. Names,
  comments and the index follow the Rails table (root V12).
  """
  use Ecto.Migration

  def change do
    create table(:login_tokens, comment: "Owner magic-link tokens, SHA-256 only (.:V9)") do
      add :token_sha256, :string,
        size: 64,
        null: false,
        comment: "Hex SHA-256 of the mailed token"

      add :expires_at, :utc_datetime_usec,
        precision: 6,
        null: false,
        comment: "Issued at + 15 minutes"

      add :used_at, :utc_datetime_usec,
        precision: 6,
        comment: "Set when redeemed; a used token never signs in again"

      timestamps(inserted_at: :created_at, precision: 6)
    end

    # The table is created empty a line above, in the same transaction, so
    # no live writer waits on this index.
    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create unique_index(:login_tokens, [:token_sha256], name: :index_login_tokens_on_token_sha256)
  end
end
