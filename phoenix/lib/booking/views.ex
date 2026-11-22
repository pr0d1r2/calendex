defmodule Calendex.Booking.Views do
  @moduledoc """
  A booking as the other nodes take it: calendar's
  `Calendex.Calendar.Invite` and mail's `Calendex.Mail.Booking`, built
  from the record (phoenix/lib C1: those nodes know no booking). The
  title is the event type's name, kept when it was switched off;
  `Meeting` once it is gone (booking README).
  """

  alias Calendex.Availability
  alias Calendex.Booking.Record
  alias Calendex.Calendar.Invite
  alias Calendex.Mail.Booking
  alias CalendexWeb.Endpoint

  @untitled "Meeting"

  @doc "The event the owner's calendar holds for it (.:V6, .:V7)."
  @spec invite(Record.t()) :: Invite.t()
  def invite(%Record{} = booking) do
    %Invite{
      id: booking.id,
      summary: title(booking),
      start_at: booking.start_at,
      end_at: booking.end_at,
      email: booking.email
    }
  end

  @doc """
  The mail value; `url` is the booker's `/b/:token` page when the raw
  token is at hand (.:V9), else nil.
  """
  @spec mail(Record.t(), String.t() | nil) :: Booking.t()
  def mail(%Record{} = booking, token \\ nil) do
    %Booking{
      id: booking.id,
      title: title(booking),
      start_at: booking.start_at,
      end_at: booking.end_at,
      name: booking.name,
      email: booking.email,
      time_zone: booking.tz,
      url: url(token),
      meet_url: booking.meet_url,
      sequence: booking.sequence
    }
  end

  @doc "The event type's name, or `Meeting` when it is gone."
  @spec title(Record.t()) :: String.t()
  def title(%Record{event_type_id: id}) do
    id
    |> Availability.event_type_by_id()
    |> name()
  end

  @doc "Event type names by id for these bookings, each asked once (`Meeting` when gone)."
  @spec titles([Record.t()]) :: %{integer() => String.t()}
  def titles(bookings) do
    bookings
    |> Enum.map(& &1.event_type_id)
    |> Enum.uniq()
    |> Map.new(&{&1, title(%Record{event_type_id: &1})})
  end

  @doc "The name of a looked-up event type, or `Meeting` for nil."
  @spec name(%{name: String.t()} | nil) :: String.t()
  def name(nil), do: @untitled
  def name(%{name: name}), do: name

  @doc "The absolute `/b/:token` link on the local server (root §I port), or nil."
  @spec url(String.t() | nil) :: String.t() | nil
  def url(nil), do: nil
  def url(token), do: Endpoint.url() <> "/b/" <> token
end
