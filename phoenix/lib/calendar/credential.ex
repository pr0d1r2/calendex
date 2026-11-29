defmodule Calendex.Calendar.Credential do
  @moduledoc """
  The owner's Google tokens (calendar §I, .:V10): at most one row, there
  while the calendar is connected; the unique index
  `index_calendar_credentials_singleton` on the constant `true` refuses a
  second (phoenix/lib/calendar B4). The refresh token is encrypted at rest
  (`Calendex.Calendar.Encrypted`); the hour-long access token is not.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias Calendex.Calendar.Encrypted
  alias Calendex.Repo

  @timestamps_opts [type: :utc_datetime_usec, inserted_at: :created_at]

  @type t :: %__MODULE__{}

  schema "calendar_credentials" do
    field :refresh_token, Encrypted
    field :access_token, :string
    field :expires_at, :utc_datetime_usec

    timestamps()
  end

  @doc "The connected credential, or nil."
  @spec current() :: t() | nil
  def current, do: Repo.one(__MODULE__)

  @doc "Whether a credential is stored, i.e. the calendar is connected."
  @spec exists?() :: boolean()
  def exists?, do: Repo.exists?(__MODULE__)

  # Every column a store replaces: the row is a new connection.
  @replaced [:refresh_token, :access_token, :expires_at, :created_at, :updated_at]

  @doc """
  Replaces any credential with the tokens of a code exchange (a Google
  token response: `access_token`, `expires_in`, `refresh_token`): one
  upsert onto the singleton index, so two stores in flight leave one row.
  A response missing one stores nothing and keeps the old row.
  """
  @spec store(map(), DateTime.t()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def store(token, now \\ DateTime.utc_now()) do
    fields =
      token
      |> access(now)
      |> Map.put(:refresh_token, token["refresh_token"])

    %__MODULE__{}
    |> changeset(fields)
    |> Repo.insert(
      on_conflict: {:replace, @replaced},
      conflict_target: {:unsafe_fragment, "((true))"},
      returning: true
    )
  end

  @doc """
  Takes a refresh response: a new access token, and the refresh token when
  Google sends one (real Google usually does not, fixtures README). A
  credential deleted meanwhile (the owner disconnected) is an error on
  `:id`, "is gone", not a raise.
  """
  @spec renew(t(), map(), DateTime.t()) :: {:ok, t()} | {:error, Ecto.Changeset.t()}
  def renew(credential, token, now \\ DateTime.utc_now()) do
    fields =
      token
      |> access(now)
      |> Map.put(:refresh_token, token["refresh_token"] || credential.refresh_token)

    credential
    |> changeset(fields)
    |> Repo.update(stale_error_field: :id, stale_error_message: "is gone")
  end

  @doc "Forgets every credential: the calendar is disconnected."
  @spec delete_all() :: :ok
  def delete_all do
    Repo.delete_all(__MODULE__)
    :ok
  end

  @doc "The changeset of these token fields; all three are required."
  @spec changeset(t(), map()) :: Ecto.Changeset.t()
  def changeset(credential, fields) do
    credential
    |> cast(fields, [:refresh_token, :access_token, :expires_at])
    |> validate_required([:refresh_token, :access_token, :expires_at])
  end

  # The access-token fields of a Google token response.
  defp access(token, now) do
    %{access_token: token["access_token"], expires_at: expires_at(token["expires_in"], now)}
  end

  defp expires_at(seconds, now) when is_integer(seconds), do: DateTime.add(now, seconds, :second)
  defp expires_at(_seconds, _now), do: nil
end
