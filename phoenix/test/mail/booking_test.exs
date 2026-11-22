defmodule Calendex.Mail.BookingTest do
  use ExUnit.Case, async: true

  alias Calendex.Mail.Booking

  setup do
    booking = %Booking{
      id: 1,
      title: "Intro",
      start_at: ~U[2026-03-29 00:30:00Z],
      end_at: ~U[2026-03-29 01:00:00Z],
      name: "Ada",
      email: "ada@example.com",
      time_zone: "Europe/Warsaw"
    }

    %{booking: booking}
  end

  test "has no booker link, no Meet link and SEQUENCE 0 unless given", %{booking: booking} do
    assert {booking.url, booking.meet_url, booking.sequence} == {nil, nil, 0}
  end

  test "shows times in the booker zone across spring-forward (.:V4)", %{booking: booking} do
    shown =
      Enum.map([Booking.local_start(booking), Booking.local_end(booking)], fn time ->
        Calendar.strftime(time, "%H:%M %Z")
      end)

    assert shown == ["01:30 CET", "03:00 CEST"]
  end

  test "shows times in the booker zone across fall-back (.:V4)", %{booking: booking} do
    booking = %{booking | start_at: ~U[2026-10-25 00:30:00Z], end_at: ~U[2026-10-25 01:30:00Z]}

    shown =
      Enum.map([Booking.local_start(booking), Booking.local_end(booking)], fn time ->
        Calendar.strftime(time, "%H:%M %Z")
      end)

    assert shown == ["02:30 CEST", "02:30 CET"]
  end
end
