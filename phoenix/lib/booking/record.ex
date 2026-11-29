defmodule Calendex.Booking.Record do
  @moduledoc """
  A booked meeting (booking §I table `bookings`). Times are UTC (.:V4);
  buffers are whole minutes over `interval` columns
  (`Calendex.Booking.Minutes`). The exclusion constraint
  `bookings_no_overlap` refuses an active booking whose padded range
  overlaps another's (.:V2): `book/3` and `move/2` answer it as
  `{:error, :taken}` (booking:V1), never a raise. The token digest is
  64 lowercase hex and unique (.:V9); a duplicate is a bug and raises.
  """
  use Ecto.Schema

  import Ecto.Changeset

  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Minutes
  alias Calendex.Booking.Token
  alias Calendex.Repo

  @timestamps_opts [type: :utc_datetime_usec, inserted_at: :created_at]

  @texts [:name, :email, :tz]

  @type t :: %__MODULE__{}

  schema "bookings" do
    field :event_type_id, :integer
    field :start_at, :utc_datetime
    field :end_at, :utc_datetime
    field :buffer_before, Minutes, default: 0
    field :buffer_after, Minutes, default: 0
    field :name, :string
    field :email, :string
    field :answers, :map, default: %{}
    field :tz, :string
    field :token_sha256, :string
    field :google_event_id, :string
    field :meet_url, :string
    field :cancelled_at, :utc_datetime_usec
    field :sequence, :integer, default: 0

    timestamps()
  end

  @doc """
  Books the offering at `start_at` for the booker's `fields` (`name`,
  `email`, `tz`, `answers`), with a fresh token: `{:ok, record, raw
  token}`, or `{:error, :taken}` when the exclusion constraint refused it.
  """
  @spec book(Offering.t(), DateTime.t(), map()) :: {:ok, t(), String.t()} | {:error, :taken}
  def book(%Offering{} = offering, start_at, fields) do
    token = Token.generate()

    attrs =
      offering
      |> times(start_at)
      |> Map.merge(fields)
      |> Map.merge(%{event_type_id: offering.id, token_sha256: Token.digest(token)})

    %__MODULE__{}
    |> change(attrs)
    |> checked()
    |> Repo.insert()
    |> booked(token)
  end

  @doc "Start, end and buffers of an offering's slot at that start."
  @spec times(Offering.t(), DateTime.t()) :: map()
  def times(%Offering{} = offering, start_at) do
    %{
      start_at: start_at,
      end_at: DateTime.add(start_at, offering.duration_min, :minute),
      buffer_before: offering.buffer_before_min,
      buffer_after: offering.buffer_after_min
    }
  end

  @doc "Whether the booker cancelled it."
  @spec cancelled?(t()) :: boolean()
  def cancelled?(%__MODULE__{cancelled_at: cancelled_at}), do: not is_nil(cancelled_at)

  @doc "Whether its start has passed at `now`: the token is gone (.:V9, booking:V4)."
  @spec started?(t(), DateTime.t()) :: boolean()
  def started?(%__MODULE__{start_at: start_at}, now), do: DateTime.compare(start_at, now) != :gt

  @doc """
  Moves it to start at `start_at`, same length and buffers, SEQUENCE + 1
  (.:V7): `{:ok, record}`, or `{:error, :taken}` when the exclusion
  constraint refused it. The caller first holds the row active
  (`Bookings.lock_active/1`, .:V9).
  """
  @spec move(t(), DateTime.t()) :: {:ok, t()} | {:error, :taken}
  def move(%__MODULE__{} = booking, start_at) do
    length = DateTime.diff(booking.end_at, booking.start_at, :second)

    booking
    |> change(
      start_at: start_at,
      end_at: DateTime.add(start_at, length, :second),
      sequence: booking.sequence + 1
    )
    |> checked()
    |> Repo.update()
    |> moved()
  end

  @doc "Keeps the calendar event's id and Meet link (.:V6)."
  @spec put_event(t(), String.t() | nil, String.t() | nil) :: t()
  def put_event(%__MODULE__{} = booking, event_id, meet_url) do
    booking
    |> change(google_event_id: event_id, meet_url: meet_url)
    |> Repo.update!()
  end

  @doc """
  The row's checks: required fields, lengths, the digest 64 hex (.:V9),
  and the constraints PostgreSQL may answer with, the exclusion (.:V2)
  and the digest's unique index (.:V9), as changeset errors.
  """
  @spec checked(Ecto.Changeset.t()) :: Ecto.Changeset.t()
  def checked(changeset) do
    changeset
    |> validate_required([:event_type_id, :start_at, :end_at, :token_sha256 | @texts])
    |> validate_length(:name, max: 255)
    |> validate_length(:email, max: 255)
    |> validate_length(:token_sha256, is: 64)
    |> validate_format(:token_sha256, ~r/\A[0-9a-f]*\z/)
    |> validate_number(:sequence, greater_than_or_equal_to: 0)
    |> exclusion_constraint(:start_at, name: :bookings_no_overlap)
    |> unique_constraint(:token_sha256, name: :index_bookings_on_token_sha256)
  end

  defp booked({:ok, booking}, token), do: {:ok, booking, token}
  defp booked({:error, changeset}, _token), do: taken(changeset)

  defp moved({:ok, booking}), do: {:ok, booking}
  defp moved({:error, changeset}), do: taken(changeset)

  @doc """
  A refused write's answer: the exclusion constraint's refusal is
  `{:error, :taken}`; anything else, a duplicate digest among it, is a
  bug and raises `Ecto.InvalidChangesetError`.
  """
  @spec taken(Ecto.Changeset.t()) :: {:error, :taken}
  def taken(changeset) do
    case changeset.errors do
      [start_at: {_message, [constraint: :exclusion, constraint_name: _name]}] ->
        {:error, :taken}

      _invalid ->
        raise Ecto.InvalidChangesetError, action: changeset.action, changeset: changeset
    end
  end
end
