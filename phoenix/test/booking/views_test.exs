defmodule Calendex.Booking.ViewsTest do
  use Calendex.DataCase, async: true

  import Calendex.Booking.Factory

  alias Calendex.Booking.Views
  alias Calendex.Calendar.Invite
  alias Calendex.Mail.Booking

  setup do
    offering = Calendex.Availability.Factory.offering(name: "Intro call")
    %{booking: book(offering, first(), meet_url: "https://meet.google.com/x", sequence: 2)}
  end

  test "invite/1 is the calendar event: booking id, title, times, booker", %{booking: booking} do
    assert Views.invite(booking) == %Invite{
             id: booking.id,
             summary: "Intro call",
             start_at: booking.start_at,
             end_at: booking.end_at,
             email: "booker@example.com"
           }
  end

  test "mail/2 carries the /b/:token link only with the raw token (.:V9)", %{booking: booking} do
    assert %Booking{url: nil, meet_url: "https://meet.google.com/x", sequence: 2} =
             Views.mail(booking)

    assert Views.mail(booking, "raw").url == CalendexWeb.Endpoint.url() <> "/b/raw"
    assert Views.mail(booking).time_zone == "Europe/Warsaw"
  end

  test "title/1 is Meeting once the event type is gone", %{booking: booking} do
    assert Views.title(%{booking | event_type_id: 0}) == "Meeting"
  end

  test "name/1 and url/1 for nothing" do
    assert Views.name(nil) == "Meeting"
    assert Views.url(nil) == nil
  end
end
