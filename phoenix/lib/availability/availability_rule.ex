defmodule Calendex.Availability.AvailabilityRule do
  @moduledoc """
  Weekly hours (availability §I `availability_rules`): on every `weekday`
  (0 Sunday .. 6 Saturday, as Rails, PostgreSQL and Go count; not
  Elixir's 1 Monday .. 7 Sunday), the owner is free from `start_time` to
  `end_time`, local wall-clock (`Calendex.Availability.TimeRange`).
  """
  use Ecto.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Calendex.Availability.TimeRange
  alias Calendex.Availability.Values.Weekly
  alias Calendex.Repo

  @fields [:weekday, :start_time, :end_time]

  @timestamps_opts [type: :utc_datetime_usec, inserted_at: :created_at]

  @type t :: %__MODULE__{}

  schema "availability_rules" do
    field :weekday, :integer
    field :start_time, :time
    field :end_time, :time

    timestamps()
  end

  @doc "A new rule from the admin form, checked (availability:V1)."
  @spec changeset(map()) :: Ecto.Changeset.t()
  def changeset(params) do
    %__MODULE__{}
    |> cast(params, @fields)
    |> validate_required([:weekday])
    |> validate_number(:weekday, greater_than_or_equal_to: 0, less_than_or_equal_to: 6)
    |> TimeRange.validate(&siblings/1)
  end

  @doc "Every rule by weekday, then start, as the admin page and slots read them."
  @spec listed() :: [t()]
  def listed do
    query = from(r in __MODULE__, order_by: [r.weekday, r.start_time])
    Repo.all(query)
  end

  @doc "The value other nodes read (availability §I)."
  @spec to_weekly(t()) :: Weekly.t()
  def to_weekly(%__MODULE__{} = rule) do
    %Weekly{
      weekday: rule.weekday,
      start_time: TimeRange.clock(rule.start_time),
      end_time: TimeRange.clock(rule.end_time)
    }
  end

  defp siblings(changeset) do
    weekday = get_field(changeset, :weekday)
    from(r in __MODULE__, where: r.weekday == ^weekday)
  end
end
