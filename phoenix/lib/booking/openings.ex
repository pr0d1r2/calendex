defmodule Calendex.Booking.Openings do
  @moduledoc """
  The free slot starts of one event type for one booker zone (.:V3): the
  slot grid (`Calendex.Booking.Grid`) with busy from the fake Google,
  asked every time (.:V5). A reschedule leaves its own booking out
  (`except`). `now` is the caller's.
  """

  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Grid
  alias Calendex.Booking.Zone
  alias Calendex.Calendar

  @enforce_keys [:offering, :zone, :now]
  defstruct [:offering, :zone, :now, except: nil]

  @type t :: %__MODULE__{
          offering: offering(),
          zone: String.t(),
          now: DateTime.t(),
          except: pos_integer() | nil
        }

  @typedoc "The event type booked: availability's value."
  @type offering :: Offering.t()

  @typedoc "Google's failure, as the calendar node answers it."
  @type google_error :: {:error, term()}

  @doc "The free starts on those local dates in the zone, Google asked."
  @spec starts(t(), Date.Range.t()) :: {:ok, [DateTime.t()]} | google_error()
  def starts(%__MODULE__{} = openings, dates) do
    {from, to} = Grid.span(dates)

    case Calendar.busy(from, to) do
      {:ok, busy} -> {:ok, Grid.starts(openings, dates, busy)}
      {:error, error} -> {:error, error}
    end
  end

  @doc "The same with Google's busy times left out (.:V5, slot page only)."
  @spec starts_without_google(t(), Date.Range.t()) :: [DateTime.t()]
  def starts_without_google(%__MODULE__{} = openings, dates),
    do: Grid.starts(openings, dates, [])

  @doc "Whether that UTC start is free now (booking:V2), Google asked."
  @spec free?(t(), DateTime.t()) :: {:ok, boolean()} | google_error()
  def free?(%__MODULE__{} = openings, start_at) do
    date = Zone.today(start_at, openings.zone)

    case starts(openings, Date.range(date, date, 1)) do
      {:ok, starts} -> {:ok, Enum.any?(starts, &(DateTime.compare(&1, start_at) == :eq))}
      {:error, error} -> {:error, error}
    end
  end
end
