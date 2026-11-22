defmodule Calendex.Auth.LoginToken do
  @moduledoc """
  A magic-link token (auth §I, auth:V1, .:V9): 256 random bits mailed to
  the owner, only their SHA-256 stored, good once within 15 minutes.
  """
  use Ecto.Schema

  import Ecto.Query

  alias Calendex.Repo

  @ttl_minutes 15

  @timestamps_opts [type: :utc_datetime_usec, inserted_at: :created_at]

  @type t :: %__MODULE__{}

  schema "login_tokens" do
    field :token_sha256, :string
    field :expires_at, :utc_datetime_usec
    field :used_at, :utc_datetime_usec

    timestamps()
  end

  @doc "A new token, good until `now` + 15 minutes; the caller mails it, the table keeps its digest."
  @spec issue(DateTime.t()) :: String.t()
  def issue(now \\ DateTime.utc_now()) do
    token =
      32
      |> :crypto.strong_rand_bytes()
      |> Base.url_encode64(padding: false)

    Repo.insert!(%__MODULE__{token_sha256: digest(token), expires_at: expiry(now)})
    token
  end

  @doc """
  True once for an issued token while `expires_at > now`. One UPDATE marks
  it used and holds the row lock, so of two concurrent redeems the second
  waits, then finds the token used.
  """
  @spec redeem(String.t(), DateTime.t()) :: boolean()
  def redeem(token, now \\ DateTime.utc_now()) do
    hex = digest(token)

    query =
      from(t in __MODULE__,
        where: t.token_sha256 == ^hex and is_nil(t.used_at) and t.expires_at > ^now
      )

    {count, _rows} = Repo.update_all(query, set: [used_at: now, updated_at: now])
    count == 1
  end

  @doc "The lowercase hex SHA-256 stored for a token."
  @spec digest(String.t()) :: String.t()
  def digest(token) do
    :sha256
    |> :crypto.hash(token)
    |> Base.encode16(case: :lower)
  end

  defp expiry(now), do: DateTime.add(now, @ttl_minutes, :minute)
end
