defmodule Calendex.MailTest do
  use ExUnit.Case, async: true

  import Calendex.Mail.Factory
  import Swoosh.TestAssertions

  alias Calendex.HubGraph
  alias Calendex.Mail
  alias Calendex.Mail.IcalReader

  test "boundary deps are the hub graph's (phoenix/lib V1)" do
    assert HubGraph.boundary_deps(Calendex.Mail) == HubGraph.hub_deps("mail")
  end

  test "deliver/2 sends a booking mail to the booker and the owner" do
    booking = build(:mail_booking)
    assert Mail.deliver(:cancel, booking) == :ok
    assert_email_sent(to: "ada@example.com")
    assert_email_sent(to: "owner@example.com")
  end

  test "booking_kinds/0 names every booking mail" do
    assert Mail.booking_kinds() == [:confirmation, :reschedule, :cancel, :reminder]
  end

  test "owner_email/0 is CALENDEX_OWNER_EMAIL (contract default)" do
    assert Mail.owner_email() == "owner@example.com"
  end

  test "ics/3 builds the RFC 5545 text for a booking (mail:V1)" do
    booking = build(:mail_booking, sequence: 5)

    vevent =
      booking
      |> Mail.ics("CANCEL", 6)
      |> IcalReader.parse!()
      |> IcalReader.component("VEVENT")

    assert {IcalReader.value(vevent, "UID"), IcalReader.value(vevent, "SEQUENCE")} == {"42", "6"}
  end
end
