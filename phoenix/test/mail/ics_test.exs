defmodule Calendex.Mail.IcsTest do
  use ExUnit.Case, async: true

  import Calendex.Mail.Factory

  alias Calendex.Mail.IcalReader
  alias Calendex.Mail.Ics

  @now ~U[2026-12-01 08:15:30Z]

  defp calendar(booking, method \\ "REQUEST", sequence \\ 0) do
    booking
    |> Ics.build(method, sequence, @now)
    |> IcalReader.parse!()
  end

  defp event(calendar), do: IcalReader.component(calendar, "VEVENT")

  # The raw value of a VEVENT property.
  defp event_value(calendar, name) do
    calendar
    |> event()
    |> IcalReader.value(name)
  end

  setup do
    booking = build(:mail_booking)
    cal = calendar(booking)
    %{calendar: cal, event: event(cal)}
  end

  test "parses as one VCALENDAR of version 2.0 with a product id (mail:V1)", %{calendar: cal} do
    assert {cal.name, IcalReader.value(cal, "VERSION"), IcalReader.value(cal, "PRODID")} ==
             {"VCALENDAR", "2.0", "-//calendex//calendex//EN"}
  end

  test "requests the event (.:V7)", %{calendar: cal} do
    assert IcalReader.value(cal, "METHOD") == "REQUEST"
  end

  test "uses the booking id as UID (.:V7)", %{calendar: cal} do
    assert event_value(cal, "UID") == "42"
  end

  test "carries the given SEQUENCE (.:V7)" do
    booking = build(:mail_booking)
    cal = calendar(booking, "REQUEST", 3)
    assert event_value(cal, "SEQUENCE") == "3"
  end

  test "stamps start, end and creation in UTC (.:V4)", %{calendar: cal} do
    stamps = Enum.map(~w(DTSTART DTEND DTSTAMP), &event_value(cal, &1))
    assert stamps == ~w(20261207T090000Z 20261207T093000Z 20261201T081530Z)
  end

  test "stamps creation now when no time is given" do
    booking = build(:mail_booking)

    stamp =
      booking
      |> Ics.build("REQUEST", 0)
      |> IcalReader.parse!()
      |> event_value("DTSTAMP")

    extended =
      Regex.replace(
        ~r/^(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)Z$/,
        stamp,
        "\\1-\\2-\\3T\\4:\\5:\\6Z"
      )

    {:ok, stamped, 0} = DateTime.from_iso8601(extended)
    assert DateTime.diff(DateTime.utc_now(), stamped) in 0..5
  end

  test "names the owner as ORGANIZER (.:V7)", %{calendar: cal} do
    assert event_value(cal, "ORGANIZER") == "mailto:owner@example.com"
  end

  test "invites the booker by name and address", %{event: event} do
    attendee = IcalReader.property(event, "ATTENDEE")

    assert {attendee.value, attendee.params} ==
             {"mailto:ada@example.com", %{"CN" => "Ada Lovelace", "RSVP" => "TRUE"}}
  end

  test "confirms a requested event", %{calendar: cal} do
    assert event_value(cal, "STATUS") == "CONFIRMED"
  end

  test "gives the Meet link as LOCATION", %{event: event} do
    assert IcalReader.text(event, "LOCATION") == "https://meet.google.com/abc-defg-hij"
  end

  test "has no LOCATION without a Meet link (.:V6)" do
    booking = build(:mail_booking, meet_url: nil)
    cal = calendar(booking)
    refute Map.has_key?(event(cal).properties, "LOCATION")
  end

  test "sends METHOD:CANCEL for the same UID, marked cancelled (.:V7)" do
    booking = build(:mail_booking)
    cal = calendar(booking, "CANCEL", 2)
    stamps = Enum.map(~w(UID SEQUENCE STATUS), &event_value(cal, &1))

    assert {IcalReader.value(cal, "METHOD"), stamps} == {"CANCEL", ["42", "2", "CANCELLED"]}
  end

  test "refuses a method other than REQUEST or CANCEL" do
    booking = build(:mail_booking)
    assert_raise ArgumentError, ~r/PUBLISH/, fn -> Ics.build(booking, "PUBLISH", 0) end
  end

  describe "TEXT that needs escaping and folding (RFC 5545 3.1, 3.3.11)" do
    setup do
      title = "Café; planning, part 1\\2\nnext line #{String.duplicate("ż", 60)}"
      booking = build(:mail_booking, title: title, name: "Ada \"Countess\"; L, \u0007")
      text = Ics.build(booking, "REQUEST", 0, @now)
      %{title: title, text: text, event: event(IcalReader.parse!(text))}
    end

    test "reads the SUMMARY back unchanged", %{title: title, event: event} do
      assert IcalReader.text(event, "SUMMARY") == title
    end

    test "folds lines over 75 octets without splitting a character", %{text: text} do
      lines = String.split(text, "\r\n")
      assert Enum.all?(lines, &(byte_size(&1) <= 75 and String.valid?(&1)))
      assert Enum.any?(lines, &String.starts_with?(&1, " "))
    end

    test "quotes the attendee name and drops what a parameter cannot hold", %{event: event} do
      assert IcalReader.property(event, "ATTENDEE").params["CN"] == "Ada Countess; L, "
    end
  end
end
