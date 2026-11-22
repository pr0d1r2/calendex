defmodule Calendex.Booking.Week do
  @moduledoc """
  One slot page (root §I `/:slug?week&tz`): 7 local dates from `first` in
  `tz` and the free starts on them. When the fake Google fails the slots
  leave its busy out and `google_down` is set, for the page notice (.:V5).
  """

  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Openings
  alias Calendex.Booking.Zone

  @date ~r/\A\d{4}-\d{2}-\d{2}\z/

  @enforce_keys [:offering, :tz, :first, :starts, :google_down]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          offering: Offering.t(),
          tz: String.t(),
          first: Date.t(),
          starts: [DateTime.t()],
          google_down: boolean()
        }

  @doc "The week of the openings from that first date, Google asked."
  @spec build(Openings.t(), Date.t()) :: t()
  def build(%Openings{} = openings, first) do
    dates = Date.range(first, Date.add(first, 6), 1)

    week = %__MODULE__{
      offering: openings.offering,
      tz: openings.zone,
      first: first,
      starts: [],
      google_down: false
    }

    case Openings.starts(openings, dates) do
      {:ok, starts} ->
        %{week | starts: starts}

      {:error, _error} ->
        %{week | starts: Openings.starts_without_google(openings, dates), google_down: true}
    end
  end

  @doc """
  The slot week of the offering in the zone from a week param (.:V3,
  .:V5); `opts` `now` (default the clock) and `except`, a booking id
  counted free.
  """
  @spec of(Offering.t(), String.t(), term(), keyword()) :: t()
  def of(%Offering{} = offering, zone, param, opts \\ []) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    openings = %Openings{offering: offering, zone: zone, now: now, except: opts[:except]}
    build(openings, first(param, zone, now))
  end

  @doc "The first date of a week param (`YYYY-MM-DD`), else today in the zone at `now`."
  @spec first(term(), String.t(), DateTime.t()) :: Date.t()
  def first(param, zone, now) do
    with true <- is_binary(param) and Regex.match?(@date, param),
         {:ok, date} <- Date.from_iso8601(param) do
      date
    else
      _other -> Zone.today(now, zone)
    end
  end

  @doc "Each of the 7 dates with its starts on the zone's wall clock, in order."
  @spec days(t()) :: [{Date.t(), [DateTime.t()]}]
  def days(%__MODULE__{} = week) do
    groups =
      week.starts
      |> Enum.map(&Zone.local(&1, week.tz))
      |> Enum.group_by(&DateTime.to_date/1)

    for offset <- 0..6 do
      date = Date.add(week.first, offset)
      {date, Map.get(groups, date, [])}
    end
  end

  @doc "The first date of the week before."
  @spec previous(t()) :: Date.t()
  def previous(%__MODULE__{first: first}), do: Date.add(first, -7)

  @doc "The first date of the week after."
  @spec following(t()) :: Date.t()
  def following(%__MODULE__{first: first}), do: Date.add(first, 7)
end
