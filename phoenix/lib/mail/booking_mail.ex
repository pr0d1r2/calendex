defmodule Calendex.Mail.BookingMail do
  @moduledoc """
  Booking mail (root §I): one plain text message per recipient, `:booker`
  or `:owner`, from one `notice/4` template. Confirmation and reschedule
  carry a METHOD:REQUEST `invite.ics`, cancel a METHOD:CANCEL one, all with
  the booking's SEQUENCE (.:V7); the reminder carries none (.:V8). Times
  show in the booker's zone in both copies (.:V4).
  """

  import Swoosh.Email

  alias Calendex.Mail.Booking
  alias Calendex.Mail.Delivery
  alias Calendex.Mail.Ics
  alias Calendex.Mail.Settings

  @typedoc "Whose copy: the booker's or the owner's."
  @type recipient :: :booker | :owner

  @verbs %{
    confirmation: "Confirmed",
    reschedule: "Rescheduled",
    cancel: "Cancelled",
    reminder: "Reminder"
  }
  @methods %{confirmation: "REQUEST", reschedule: "REQUEST", cancel: "CANCEL", reminder: nil}

  @doc "One message of that kind for that recipient."
  @spec build(Delivery.booking_kind(), Booking.t(), recipient()) :: Swoosh.Email.t()
  def build(kind, %Booking{} = booking, to) do
    moment = moment(booking)

    new()
    |> from(Settings.owner_email())
    |> to(recipient(booking, to))
    |> subject("#{Map.fetch!(@verbs, kind)}: #{moment}")
    |> text_body(notice(booking, to, intro(kind, to, booking), moment))
    |> attach(Map.fetch!(@methods, kind), booking)
  end

  @doc """
  The body: the intro line, the time, then the Meet line (the owner hears
  when there is none, .:V6) and, for the booker only, the booking link
  when the caller still holds it (.:V9).
  """
  @spec notice(Booking.t(), recipient(), String.t(), String.t()) :: String.t()
  def notice(%Booking{} = booking, to, intro, moment) do
    lines =
      [intro, "", "When: " <> moment] ++ meet(booking.meet_url, to) ++ manage(booking.url, to)

    Enum.map_join(lines, &(&1 <> "\n"))
  end

  defp recipient(_booking, :owner), do: Settings.owner_email()
  defp recipient(booking, :booker), do: booking.email

  defp attach(email, nil, _booking), do: email

  defp attach(email, method, booking) do
    ics = Ics.build(booking, method, booking.sequence)

    attachment(
      email,
      Swoosh.Attachment.new({:data, ics},
        filename: "invite.ics",
        content_type: "text/calendar; method=#{method}"
      )
    )
  end

  defp intro(:confirmation, :booker, _booking), do: "Your booking is confirmed."
  defp intro(:reschedule, :booker, _booking), do: "Your booking has moved to a new time."
  defp intro(:cancel, :booker, _booking), do: "Your booking is cancelled."
  defp intro(:reminder, :booker, _booking), do: "Your booking starts in 24 hours."
  defp intro(:confirmation, :owner, booking), do: "#{who(booking)} booked a meeting with you."
  defp intro(:reschedule, :owner, booking), do: "#{who(booking)} moved their booking."
  defp intro(:cancel, :owner, booking), do: "#{who(booking)} cancelled their booking."

  defp intro(:reminder, :owner, booking),
    do: "Your meeting with #{who(booking)} starts in 24 hours."

  defp who(booking), do: "#{booking.name} <#{booking.email}>"

  defp meet(nil, :owner), do: ["No Google Meet link: the calendar event was not created."]
  defp meet(nil, :booker), do: []
  defp meet(url, _to), do: ["Join with Google Meet: " <> url]

  defp manage(url, :booker) when is_binary(url), do: ["Reschedule or cancel: " <> url]
  defp manage(_url, _to), do: []

  # Event and time in the booker's zone, for subject and body (.:V4):
  # `Intro call, Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)`.
  defp moment(booking) do
    start =
      booking
      |> Booking.local_start()
      |> Calendar.strftime("%A %-d %B %Y, %H:%M")

    finish =
      booking
      |> Booking.local_end()
      |> Calendar.strftime("%H:%M")

    "#{booking.title}, #{start}-#{finish} (#{booking.time_zone})"
  end
end
