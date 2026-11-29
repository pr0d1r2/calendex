defmodule Calendex.Reminder do
  @moduledoc """
  The reminder node: one reminder per booking at start − 24 h (.:V8),
  mailed to booker and owner by `Calendex.Reminder.ReminderJob`. It
  follows booking's changes inside the write's transaction
  (`Calendex.Booking.follow/2`, .:V8): booked and rescheduled queue a
  reminder, one per booking and SEQUENCE, cancelled needs nothing.
  Nothing is ever dequeued: each job carries the booking's SEQUENCE when
  it was queued and sends nothing once the booking is cancelled, moved
  or started (reminder:V1, reminder:V2). `rails/packs/reminder/README.md` holds the
  readings every build copies; `README.md` here the Phoenix choices.

  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).
  """
  use Boundary, top_level?: true, deps: [Calendex.Booking, Calendex.Mail, Calendex, CalendexWeb]

  alias Calendex.Reminder.Follower
  alias Calendex.Reminder.Schedule

  @doc "How long before a booking's start its reminder goes: 24 h, in seconds (Rails `LEAD`)."
  @spec lead() :: 86_400
  defdelegate lead, to: Schedule

  @doc """
  Queues the reminder for the booking with that id at start − 24 h, as of
  `now`: `{:ok, job}`, or `:none` for no booking, a cancelled one, or one
  whose start − 24 h is already past (made, or moved, less than 24 h
  before its start: reminder:V1). Exactly 24 h ahead still gets one.
  """
  @spec schedule(term(), DateTime.t()) :: Schedule.result()
  defdelegate schedule(id, now), to: Schedule

  @doc "The booking changes reminder follows: booked and rescheduled (Rails `FOLLOWED`)."
  @spec followed() :: [Follower.kind(), ...]
  defdelegate followed, to: Follower

  @doc """
  Schedules on every `followed/0` event, from now on; called once, at
  application start (Rails `Reminder.follow`). Calling it again changes
  nothing.
  """
  @spec follow() :: :ok
  defdelegate follow, to: Follower
end
