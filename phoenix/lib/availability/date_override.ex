defmodule Calendex.Availability.DateOverride do
  @moduledoc """
  Hours added to or removed from one local date (availability §I
  `date_overrides`, .:V3): `add` opens `start_time`..`end_time` on `date`
  whatever the weekly rules say; `remove` closes it, and wins over both.
  Two ranges of one kind on one date may not overlap
  (`Calendex.Availability.TimeRange`).
  """
  use Ecto.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Calendex.Availability.TimeRange
  alias Calendex.Availability.Values.Override
  alias Calendex.Repo

  @kinds ["add", "remove"]
  @fields [:date, :start_time, :end_time, :kind]

  @timestamps_opts [type: :utc_datetime_usec, inserted_at: :created_at]

  @type t :: %__MODULE__{}

  schema "date_overrides" do
    field :date, :date
    field :start_time, :time
    field :end_time, :time
    field :kind, :string

    timestamps()
  end

  @doc "The kinds an override may be: `add`, `remove`."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds

  @doc "A new override from the admin form, checked (availability:V1)."
  @spec changeset(map()) :: Ecto.Changeset.t()
  def changeset(params) do
    %__MODULE__{}
    |> cast(params, @fields)
    |> validate_required([:date, :kind])
    |> validate_inclusion(:kind, @kinds, message: "is not included in the list")
    |> TimeRange.validate(&siblings/1)
  end

  @doc "Every override by date, then start, as the admin page reads them."
  @spec listed() :: [t()]
  def listed do
    __MODULE__
    |> ordered()
    |> Repo.all()
  end

  @doc "The overrides from `first` to `last`, both included, as values slots reads."
  @spec between(Date.t(), Date.t()) :: [Override.t()]
  def between(first, last) do
    query = from(o in __MODULE__, where: o.date >= ^first and o.date <= ^last)

    query
    |> ordered()
    |> Repo.all()
    |> Enum.map(&to_override/1)
  end

  @doc "The value other nodes read (availability §I)."
  @spec to_override(t()) :: Override.t()
  def to_override(%__MODULE__{} = override) do
    %Override{
      date: override.date,
      start_time: TimeRange.clock(override.start_time),
      end_time: TimeRange.clock(override.end_time),
      kind: kind(override.kind)
    }
  end

  defp kind("add"), do: :add
  defp kind("remove"), do: :remove

  defp ordered(query), do: from(o in query, order_by: [o.date, o.start_time])

  # Ranges of the same kind on the same date may not overlap.
  defp siblings(changeset) do
    date = get_field(changeset, :date)
    kind = get_field(changeset, :kind)
    from(o in __MODULE__, where: o.date == ^date and o.kind == ^kind)
  end
end
