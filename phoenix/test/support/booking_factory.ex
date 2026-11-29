defmodule Calendex.Booking.Factory do
  @moduledoc """
  The booking node's test world (ExMachina), as the Rails spec support
  builds it: the owner (Europe/Warsaw) works Monday to Friday
  09:00-17:00; event type `intro-30` lasts 30 minutes.

  The bookings exclusion constraint (.:V2) makes an insert wait for any
  open transaction holding an overlapping row, so two async tests booking
  the same time in their sandbox transactions block, or deadlock, each
  other. Each test process therefore takes its own working day, 2 to 6
  weeks ahead (`day/0`), handed out in turn: past any notice, inside the
  60-day horizon, and apart from every test running beside it.
  """
  # Test support reaches into the availability node's factory too.
  use Boundary, top_level?: true, check: [in: false, out: false]
  use ExMachina.Ecto, repo: Calendex.Repo

  alias Calendex.Availability.Factory
  alias Calendex.Availability.Values.Offering
  alias Calendex.Booking.Record
  alias Calendex.Booking.Token

  @zone "Europe/Warsaw"

  @days 25

  @doc "This test's working day, 2 to 6 weeks ahead, in the owner's zone."
  @spec day() :: Date.t()
  def day do
    case Process.get(__MODULE__) do
      nil -> Process.put(__MODULE__, take_day())
      _taken -> :ok
    end

    Process.get(__MODULE__)
  end

  @doc "The first date of this test's slot page: its working day."
  @spec week() :: Date.t()
  def week, do: day()

  @doc """
  Starts the day counter, once, before any test (test_helper.exs). Days
  go out in turn from one `:atomics` counter: `System.unique_integer/1`
  also counts every other unique integer the VM hands out, so two tests
  running side by side could draw the same day modulo 25 and block, or
  deadlock, each other (booking B1).
  """
  @spec start() :: :ok
  def start, do: :persistent_term.put(__MODULE__, :atomics.new(1, signed: false))

  defp take_day do
    number =
      __MODULE__
      |> :persistent_term.get()
      |> :atomics.add_get(1, 1)
      |> rem(@days)

    today =
      @zone
      |> DateTime.now!(Tz.TimeZoneDatabase)
      |> DateTime.to_date()

    monday = Date.add(today, 15 - Date.day_of_week(today))
    Date.add(monday, div(number, 5) * 7 + rem(number, 5))
  end

  @doc "That local wall-clock time in Europe/Warsaw on `date`, as UTC."
  @spec at(Date.t(), Time.t()) :: DateTime.t()
  def at(date, time) do
    date
    |> DateTime.new!(time, @zone, Tz.TimeZoneDatabase)
    |> DateTime.shift_zone!("Etc/UTC", Tz.TimeZoneDatabase)
  end

  @doc "This test's first slot: 09:00 Warsaw on its working day, as UTC."
  @spec first() :: DateTime.t()
  def first, do: at(week(), ~T[09:00:00])

  @doc "The owner's weekly hours and an active event type `intro-30`: its Offering."
  @spec seed(keyword()) :: Offering.t()
  def seed(fields \\ []) do
    Enum.each(1..5, &Factory.insert(:rule, weekday: &1))
    Factory.offering([slug: "intro-30"] ++ fields)
  end

  @doc "A stored booking of the offering at that start; a unique raw token unless given."
  @spec book(Offering.t(), DateTime.t(), keyword()) :: Record.t()
  def book(%Offering{} = offering, start_at, fields \\ []) do
    {token, fields} = Keyword.pop_lazy(fields, :token, &Token.generate/0)
    times = Record.times(offering, start_at)

    insert(
      :booking,
      [event_type_id: offering.id, token_sha256: Token.digest(token)] ++
        Map.to_list(times) ++ fields
    )
  end

  @doc "A booking row of the Rails factory's values."
  @spec booking_factory() :: Record.t()
  def booking_factory do
    start_at = first()

    %Record{
      event_type_id: 1,
      start_at: start_at,
      end_at: DateTime.add(start_at, 30, :minute),
      name: "Ada Lovelace",
      email: "booker@example.com",
      tz: @zone,
      token_sha256: sequence(:token_sha256, &Token.digest("token-#{&1}"))
    }
  end
end
