defmodule Calendex.Mail.Ics do
  @moduledoc """
  RFC 5545 text for one booking (mail:V1, .:V7): UID = booking id, the
  caller's SEQUENCE, METHOD REQUEST or CANCEL, ORGANIZER = owner. Lines end
  in CRLF and fold at 75 octets; TEXT values are escaped.
  """

  alias Calendex.Mail.Booking
  alias Calendex.Mail.Settings

  @prodid "-//calendex//calendex//EN"
  @methods ["REQUEST", "CANCEL"]

  @doc """
  The calendar for `booking` as CRLF-terminated, folded lines; `now` is
  DTSTAMP. Raises ArgumentError for a method other than REQUEST or CANCEL.
  """
  @spec build(Booking.t(), String.t(), non_neg_integer(), DateTime.t()) :: String.t()
  def build(booking, method, sequence, now \\ DateTime.utc_now())

  def build(%Booking{} = booking, method, sequence, now) when method in @methods do
    [
      ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:" <> @prodid, "METHOD:" <> method],
      "BEGIN:VEVENT",
      identity(booking, method, sequence),
      times(booking, now),
      people(booking),
      details(booking),
      "END:VEVENT",
      "END:VCALENDAR"
    ]
    |> List.flatten()
    |> Enum.map_join(&(fold(&1, 75) <> "\r\n"))
  end

  def build(_booking, method, _sequence, _now) do
    raise ArgumentError, "method #{inspect(method)} is not REQUEST or CANCEL"
  end

  defp identity(booking, method, sequence) do
    ["UID:#{booking.id}", "SEQUENCE:#{sequence}", "STATUS:" <> status(method)]
  end

  defp status("CANCEL"), do: "CANCELLED"
  defp status("REQUEST"), do: "CONFIRMED"

  defp times(booking, now) do
    for {name, time} <- [DTSTAMP: now, DTSTART: booking.start_at, DTEND: booking.end_at] do
      "#{name}:" <> stamp(time)
    end
  end

  defp stamp(time) do
    time
    |> DateTime.shift_zone!("Etc/UTC")
    |> Calendar.strftime("%Y%m%dT%H%M%SZ")
  end

  defp people(booking) do
    attendee = "ATTENDEE;CN=#{quote_param(booking.name)};RSVP=TRUE:mailto:#{booking.email}"
    ["ORGANIZER:mailto:" <> Settings.owner_email(), attendee]
  end

  defp details(%Booking{title: title, meet_url: nil}), do: ["SUMMARY:" <> escape(title)]

  defp details(%Booking{title: title, meet_url: meet}) do
    ["SUMMARY:" <> escape(title), "LOCATION:" <> escape(meet)]
  end

  # TEXT escaping (RFC 5545 3.3.11).
  defp escape(value) do
    escaped = Regex.replace(~r/[\\;,]/, value, &("\\" <> &1))
    Regex.replace(~r/\r?\n/, escaped, "\\\\n")
  end

  # A quoted parameter value (RFC 5545 3.2): no DQUOTE, no control.
  defp quote_param(value), do: ~s("#{Regex.replace(~r/[[:cntrl:]"]/u, value, "")}")

  # Folding (RFC 5545 3.1): at most 75 octets a line, continuation lines
  # start with one space, a character is never cut in two.
  defp fold(line, limit) when byte_size(line) <= limit, do: line

  defp fold(line, limit) do
    cut = Enum.find(limit..1//-1, &String.valid?(binary_part(line, 0, &1)))
    <<head::binary-size(^cut), rest::binary>> = line
    head <> "\r\n " <> fold(rest, 74)
  end
end
