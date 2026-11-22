defmodule Calendex.Repo.Migrations.CreateCalendarCredentials do
  @moduledoc """
  The owner's Google credentials of the calendar node (calendar §I, .:V10):
  one row while connected, none after disconnect. Names and comments follow
  the Rails table (root V12).
  """
  use Ecto.Migration

  def change do
    create table(:calendar_credentials,
             comment: "Owner Google OAuth tokens, one row while connected (.:V10)"
           ) do
      add :refresh_token, :text,
        null: false,
        comment: "Ciphertext of the refresh token, keyed from CALENDEX_SECRET_KEY (.:V10)"

      add :access_token, :text, null: false, comment: "Bearer token for the calendar API"

      add :expires_at, :utc_datetime_usec,
        precision: 6,
        null: false,
        comment: "When Google said the access token expires"

      timestamps(inserted_at: :created_at, precision: 6)
    end
  end
end
