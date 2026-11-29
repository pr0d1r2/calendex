defmodule Calendex.Reminder.Follower do
  @moduledoc """
  Follows booking's changes (`Calendex.Booking.follow/2`) under the name
  `"calendex-reminder"`: booked and rescheduled queue the booking's
  reminder (Rails `Reminder.follow`). It runs inside the write's
  transaction, so the reminder commits with the change (.:V8); what Oban
  refuses answers `{:error, _}`, and booking rolls the change back rather
  than lose the reminder (reminder B1). `Calendex.Reminder` delegates here.
  """

  alias Calendex.Booking
  alias Calendex.Reminder.Schedule

  @name "calendex-reminder"
  @followed [:booked, :rescheduled]

  @typedoc "A booking change."
  @type kind :: :booked | :rescheduled | :cancelled

  @doc "See `Calendex.Reminder.followed/0`."
  @spec followed() :: [:booked | :rescheduled, ...]
  def followed, do: @followed

  @doc "See `Calendex.Reminder.follow/0`."
  @spec follow() :: :ok
  def follow, do: Booking.follow(@name, &__MODULE__.changed/2)

  @doc """
  A booking change: on a followed one, schedules that booking's reminder
  as of now (`Schedule.schedule/2`'s answer); on any other, `:none`.
  """
  @spec changed(kind(), pos_integer()) :: Schedule.result()
  def changed(kind, id) when kind in @followed, do: Schedule.schedule(id, DateTime.utc_now())
  def changed(_kind, _id), do: :none
end
