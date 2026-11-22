defmodule Calendex.Reminder.Follower do
  @moduledoc """
  Follows booking's committed changes (`Calendex.Booking.events/0`): one
  `:telemetry` handler, `"calendex-reminder"`, schedules the booking's
  reminder on booked and rescheduled (Rails `Reminder.follow`). It runs in
  the process that announced the change, after booking's commit.
  `Calendex.Reminder` delegates here.
  """

  alias Calendex.Booking
  alias Calendex.Reminder.Schedule

  require Logger

  @handler "calendex-reminder"

  @typedoc "A booking event name."
  @type event :: [atom(), ...]

  @doc "See `Calendex.Reminder.followed/0`."
  @spec followed() :: [event(), ...]
  def followed do
    Booking.events()
    |> Map.take([:booked, :rescheduled])
    |> Map.values()
  end

  @doc "See `Calendex.Reminder.follow/0`."
  @spec follow() :: :ok
  def follow do
    case :telemetry.attach_many(@handler, followed(), &__MODULE__.changed/4, nil) do
      :ok -> :ok
      {:error, :already_exists} -> :ok
    end
  end

  @doc """
  A followed event, metadata `%{id: id}`: schedules that booking's
  reminder as of now. An error is logged, not raised: `:telemetry`
  detaches a handler that raises, and every later booking would then go
  without a reminder (README).
  """
  @spec changed(event(), map(), map(), term()) :: :ok
  def changed(_event, _measurements, metadata, _config) do
    metadata
    |> Map.fetch!(:id)
    |> Schedule.schedule(DateTime.utc_now())

    :ok
  rescue
    error ->
      Logger.error("reminder not scheduled for #{inspect(metadata)}: #{Exception.message(error)}")
  end
end
