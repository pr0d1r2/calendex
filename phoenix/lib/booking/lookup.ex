defmodule Calendex.Booking.Lookup do
  @moduledoc """
  What `Calendex.Booking` hands other nodes (booking §I): bookings as
  values and the change events. The facade delegates here, so the facade
  stays its boundary's manifest.
  """

  alias Calendex.Booking.Bookings
  alias Calendex.Booking.Events
  alias Calendex.Booking.Summary
  alias Calendex.Booking.Views
  alias Calendex.Mail.Booking

  @typedoc "A booking as other nodes see it."
  @type summary :: Summary.t()

  @typedoc "A booking as mail sends it."
  @type mail :: Booking.t()

  @typedoc "A follower of booking changes."
  @type follower :: Events.follower()

  @typedoc "A UTC moment."
  @type time :: DateTime.t()

  @doc "See `Calendex.Booking.find/1`."
  @spec find(term()) :: Summary.t() | nil
  def find(id) do
    id
    |> Bookings.find()
    |> summary()
  end

  @doc "See `Calendex.Booking.mail/1`."
  @spec mail(term()) :: Booking.t() | nil
  def mail(id) do
    case Bookings.find(id) do
      nil -> nil
      booking -> Views.mail(booking)
    end
  end

  @doc "See `Calendex.Booking.upcoming/2`."
  @spec upcoming(DateTime.t(), DateTime.t()) :: [Summary.t()]
  def upcoming(from, to) do
    from
    |> Bookings.starting(to)
    |> Enum.map(&Summary.from/1)
  end

  @doc "See `Calendex.Booking.active?/1`."
  @spec active?(summary()) :: boolean()
  defdelegate active?(summary), to: Summary

  @doc "See `Calendex.Booking.follow/2`."
  @spec follow(term(), follower()) :: :ok
  defdelegate follow(name, fun), to: Events

  defp summary(nil), do: nil
  defp summary(booking), do: Summary.from(booking)
end
