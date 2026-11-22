defmodule Calendex.Mail.BookingMailTest do
  use ExUnit.Case, async: true

  import Calendex.Mail.Factory

  alias Calendex.Mail.BookingMail
  alias Calendex.Mail.IcalReader

  @moment "Intro call, Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)"

  defp message(kind, to, booking \\ build(:mail_booking, sequence: 1)),
    do: BookingMail.build(kind, booking, to)

  defp invite(email) do
    [attachment] = email.attachments
    IcalReader.parse!(attachment.data)
  end

  # mail:V2: recipient, subject and body tokens for every booking kind.
  for {kind, verb, booker_line, owner_line} <- [
        {:confirmation, "Confirmed", "Your booking is confirmed.", "booked a meeting with you."},
        {:reschedule, "Rescheduled", "Your booking has moved to a new time.",
         "moved their booking."},
        {:cancel, "Cancelled", "Your booking is cancelled.", "cancelled their booking."},
        {:reminder, "Reminder", "Your booking starts in 24 hours.",
         "Your meeting with Ada Lovelace"}
      ] do
    describe "#{kind}" do
      test "goes to the booker, from the owner" do
        email = message(unquote(kind), :booker)
        assert {email.to, email.from} == {[{"", "ada@example.com"}], {"", "owner@example.com"}}
      end

      test "goes to the owner as its own message" do
        assert message(unquote(kind), :owner).to == [{"", "owner@example.com"}]
      end

      test "names the kind, event and time in the booker zone in the subject (.:V4)" do
        assert message(unquote(kind), :booker).subject == unquote(verb) <> ": " <> @moment
      end

      test "is plain text only" do
        assert message(unquote(kind), :booker).html_body == nil
      end

      test "tells the booker what happened, when and where to manage it" do
        body = message(unquote(kind), :booker).text_body

        for token <- [
              unquote(booker_line),
              "When: " <> @moment,
              "meet.google.com/abc-defg-hij",
              "Reschedule or cancel: http://localhost:3101/b/abc123"
            ] do
          assert body =~ token
        end
      end

      test "tells the owner who did it, without the booker link" do
        body = message(unquote(kind), :owner).text_body
        assert body =~ unquote(owner_line)
        assert body =~ "ada@example.com"
        refute body =~ "/b/abc123"
      end
    end
  end

  describe "the .ics attached (mail:V1, .:V7)" do
    test "requests the event on confirmation with the booking SEQUENCE" do
      cal = invite(message(:confirmation, :booker))
      vevent = IcalReader.component(cal, "VEVENT")

      assert {IcalReader.value(cal, "METHOD"), IcalReader.value(vevent, "SEQUENCE")} ==
               {"REQUEST", "1"}
    end

    test "requests the same UID on reschedule with the caller SEQUENCE" do
      cal = invite(message(:reschedule, :owner, build(:mail_booking, sequence: 2)))
      vevent = IcalReader.component(cal, "VEVENT")

      assert {IcalReader.value(vevent, "UID"), IcalReader.value(vevent, "SEQUENCE")} ==
               {"42", "2"}
    end

    test "cancels the event on cancel" do
      cal = invite(message(:cancel, :booker))
      assert IcalReader.value(cal, "METHOD") == "CANCEL"
    end

    test "is sent as invite.ics, text/calendar with its method" do
      [attachment] = message(:cancel, :owner).attachments

      assert {attachment.filename, attachment.content_type} ==
               {"invite.ics", "text/calendar; method=CANCEL"}
    end

    test "is not attached to a reminder (.:V8)" do
      assert message(:reminder, :booker).attachments == []
    end
  end

  describe "without a Meet link (.:V6)" do
    test "tells the owner the calendar event was not created" do
      body = message(:confirmation, :owner, build(:mail_booking, meet_url: nil)).text_body
      assert body =~ "No Google Meet link: the calendar event was not created."
    end

    test "leaves the Meet line out for the booker" do
      refute message(:confirmation, :booker, build(:mail_booking, meet_url: nil)).text_body =~
               "Meet"
    end
  end

  test "leaves the booker link out when there is none, as in a reminder (.:V9)" do
    refute message(:reminder, :booker, build(:mail_booking, url: nil)).text_body =~
             "Reschedule or cancel"
  end

  describe "notice/4, the one body template" do
    defp show(opts \\ []) do
      {to, rest} = Keyword.pop(opts, :to, :booker)
      {intro, attrs} = Keyword.pop(rest, :intro, "Intro line.")
      booking = build(:mail_booking, attrs)
      BookingMail.notice(booking, to, intro, "Intro call, Monday")
    end

    test "is the intro, the time, the Meet link and the booking link, line by line" do
      assert show() ==
               "Intro line.\n\nWhen: Intro call, Monday\n" <>
                 "Join with Google Meet: https://meet.google.com/abc-defg-hij\n" <>
                 "Reschedule or cancel: http://localhost:3101/b/abc123\n"
    end

    test "gives the owner the Meet link but not the booker link" do
      body = show(to: :owner)
      assert body =~ "Join with Google Meet"
      refute body =~ "/b/abc123"
    end

    test "tells the owner when there is no Meet link (.:V6)" do
      assert show(to: :owner, meet_url: nil) =~ "No Google Meet link"
    end

    test "says nothing of Meet to the booker without a link" do
      refute show(meet_url: nil) =~ "Meet"
    end

    test "leaves the booker link out without one" do
      refute show(url: nil) =~ "Reschedule"
    end

    test "does not HTML-escape a plain text mail" do
      assert show(intro: "O'Brien & Co <x@example.com>") =~ "O'Brien & Co <x@example.com>"
    end
  end
end
