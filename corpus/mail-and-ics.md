# Mail and .ics

Every build sends its mail over plain SMTP to one local Mailpit (root C7): the owner's magic link, and the confirmation, reschedule, cancel and 24 h reminder mails, each sent once to the booker and once to the owner (root §I mail). Confirmation and reschedule carry an `invite.ics` with `METHOD:REQUEST`, cancel one with `METHOD:CANCEL`. All of them use UID = booking id and the booking's SEQUENCE, which every reschedule raises by one (root V7). The reminder carries no `.ics` (root V8).

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| public API | `Mailing.deliver(kind, subject)` and `Mailing.ics` in `rails/packs/mail/app/public/mailing.rb` | `Calendex.Mail.deliver/2` and `ics/3` in `phoenix/lib/mail/mail.ex`, delegating to `Calendex.Mail.Delivery` | `(*Mailer).DeliverLogin`, `DeliverBooking` and `ICS` in `go/internal/mail/mail.go` | same as go |
| values mail receives | `Mailing::Booking`, `Mailing::Login` in `rails/packs/mail/app/public/mailing/` | structs `Calendex.Mail.Booking` (`phoenix/lib/mail/booking.ex`) and `Calendex.Mail.Login` | structs `mail.Booking`, `mail.Login` in `go/internal/mail/mail.go` | same as go |
| SMTP settings | `Mailing::SmtpSettings.parse` (`rails/packs/mail/app/models/mailing/smtp_settings.rb`), read at boot by `rails/packs/mail/config/initializers/mailing.rb` from `mailing.yml` | `Calendex.Mail.SmtpSettings.parse/1`, env read in `phoenix/config/runtime.exs`, relay passed on every send by `Calendex.Mail.Settings.smtp_settings/0` | `parseSMTPURL` and `ConfigFromEnv` in `go/internal/mail/config.go` | same as go |
| transport | Action Mailer SMTP delivery, `deliver_now` | Swoosh SMTP adapter over gen_smtp (`Calendex.Mail.Mailer`, adapter set in `phoenix/config/config.exs`) | `net/smtp`, one conversation per message with a 30 s deadline (`smtpSettings.send`, `converse` in `go/internal/mail/smtp.go`) | same as go |
| message building | `Mailing::BookingMailer#notify` (`rails/packs/mail/app/mailers/mailing/booking_mailer.rb`), Action Mailer builds the MIME | `Calendex.Mail.BookingMail.build/3`, a `Swoosh.Email` pipeline | `message.bytes` and `writeParts` in `go/internal/mail/message.go`, MIME written by hand with `mime/multipart` | same as go |
| templates | ERB `notice.text.erb` and `magic_link.text.erb` plus `rails/packs/mail/config/locales/en.yml` | plain strings in `BookingMail.notice/4`, `intro/3`, `LoginMail.build/1` (no HEEx, no Gettext) | constants and `wordingFor`, `noticeBody`, `loginBody` in `go/internal/mail/notice.go` (no templ) | same as go |
| `.ics` builder | `Mailing::Ics` (`rails/packs/mail/app/models/mailing/ics.rb`), with `Text.escape`, `quote`, `fold` | `Calendex.Mail.Ics.build/4` (`phoenix/lib/mail/ics.ex`), DTSTAMP is the fourth argument | `buildICS`, `escapeText`, `quoteParam`, `fold` in `go/internal/mail/ics.go` | same as go |
| METHOD and STATUS | `METHODS` constant, checked in `initialize` | guard `when method in @methods`, `status/1` clauses | `type Method string`, `MethodRequest`, `MethodCancel`, `ErrMethod` | same as go |
| who mails | `Booking::NoticeJob#notify`, `Reminder::ReminderJob#perform`, `Auth::MagicLinkJob#perform` | `Calendex.Booking.NoticeJob`, `Calendex.Reminder.ReminderJob`, `Calendex.Auth.MagicLinkJob` | `mailWorker` in `go/internal/booking/mailjob.go`, one job per copy, queued by the notice and by `worker.Work` in `go/internal/reminder/job.go`, `magicLinkWorker.Work` in `go/internal/auth/job.go` | same as go; the `/b/:token` link in the mail uses port 3104 (`withPort` in `go/cmd/calendex-fiber/main.go`) |
| iCal reader in tests | `rails/packs/mail/spec/support/ical_reader.rb` | `phoenix/test/support/ical_reader.ex`, ported from Rails | `readICal` in `go/internal/mail/ics_test.go` | same as go |
| SMTP in tests | Action Mailer `:test` delivery | Swoosh test adapter; `phoenix/test/mail/mailer_test.exs` sends once to the real Mailpit | in-process fake SMTP server in `go/internal/mail/smtp_test.go` | same as go |

## Rails → Phoenix

- An Action Mailer class with `.with(...).deliver_now` becomes a function that builds a `Swoosh.Email` struct by piping, then one `Mailer.deliver!/2` call. The mailer module (`use Swoosh.Mailer`) does nothing else. `phoenix/lib/mail/booking_mail.ex`:

  ```elixir
  def build(kind, %Booking{} = booking, to) do
    moment = moment(booking)

    new()
    |> from(Settings.owner_email())
    |> to(recipient(booking, to))
    |> subject("#{Map.fetch!(@verbs, kind)}: #{moment}")
    |> text_body(notice(booking, to, intro(kind, to, booking), moment))
    |> attach(Map.fetch!(@methods, kind), booking)
  end
  ```

- The `t(".#{owner? ? 'owner' : 'booker'}")` locale lookup becomes one function clause per (kind, recipient) pair. Pattern matching in the function head plays the role of the locale tree:

  ```elixir
  defp intro(:confirmation, :booker, _booking), do: "Your booking is confirmed."
  defp intro(:reschedule, :booker, _booking), do: "Your booking has moved to a new time."
  defp intro(:cancel, :booker, _booking), do: "Your booking is cancelled."
  defp intro(:reminder, :booker, _booking), do: "Your booking starts in 24 hours."
  defp intro(:confirmation, :owner, booking), do: "#{who(booking)} booked a meeting with you."
  ```

- `raise ArgumentError` inside `Mailing::Ics#initialize` becomes a guard on the function head plus a catch-all clause that raises. `phoenix/lib/mail/ics.ex`:

  ```elixir
  def build(%Booking{} = booking, method, sequence, now) when method in @methods do
  ```

- Ruby's `byteslice(...).scrub('')` (cut at 75 octets, drop a broken character) becomes a binary pattern match with a size taken from a variable:

  ```elixir
  defp fold(line, limit) do
    cut = Enum.find(limit..1//-1, &String.valid?(binary_part(line, 0, &1)))
    <<head::binary-size(^cut), rest::binary>> = line
    head <> "\r\n " <> fold(rest, 74)
  end
  ```

- `config_for(...mailing.yml)` in an initializer becomes `config/runtime.exs` plus `Application.fetch_env!/2`. Both read ENV once, at boot:

  ```elixir
  defp settings, do: Application.fetch_env!(:calendex, Calendex.Mail)
  ```

## Rails → Go

- Rails' one polymorphic `Mailing.deliver(kind, subject)` becomes two typed methods on a `*Mailer` value. Go has no `Login | Booking` union type. Configuration is passed in, not read from a global. `go/internal/mail/config.go`:

  ```go
  func ConfigFromEnv(getenv func(string) string) Config {
      return Config{
          OwnerEmail: cmp.Or(getenv("CALENDEX_OWNER_EMAIL"), DefaultOwnerEmail),
          SMTPURL:    cmp.Or(getenv("SMTP_URL"), DefaultSMTPURL),
      }
  }
  ```

- What Action Mailer did for you (multipart body, attachment headers, encodings) is written out with the standard library. `go/internal/mail/message.go`:

  ```go
  invite, _ := parts.CreatePart(textproto.MIMEHeader{
      typeField: {mime.FormatMediaType("text/calendar", map[string]string{
          "charset": "UTF-8", "method": string(msg.method), "name": icsName,
      })},
      codingField:           {"base64"},
      "Content-Disposition": {mime.FormatMediaType("attachment", map[string]string{"filename": icsName})},
  })
  writeBase64(invite, msg.ics)
  ```

- The locale file becomes a `switch` that returns a small struct holding the wording and the `.ics` METHOD of each kind. `go/internal/mail/notice.go`:

  ```go
  case Cancel:
      return wording{
          subject: "Cancelled", booker: "Your booking is cancelled.",
          owner: "%s <%s> cancelled their booking.", method: MethodCancel,
      }, true
  ```

- The SMTP conversation is explicit, so you decide which failures count. Once the server has accepted DATA, the mail has been sent, and a failed QUIT must not make the job retry. `go/internal/mail/smtp.go`:

  ```go
  // The server took the message at the end of DATA; a failed QUIT must
  // not make the caller's job retry and send it twice.
  _ = client.Quit()
  ```

- `scrub` becomes a walk back to a UTF-8 rune start:

  ```go
  for len(line) > limit {
      cut := limit
      for !utf8.RuneStart(line[cut]) {
          cut--
      }
  ```

## Rails → go-fiber

- Mail lives below HTTP, so go-fiber runs the go build's mail code unchanged (`internal/app.Wire` builds one `*mail.Mailer` for both stacks). The only difference is the absolute `/b/:token` and `/login/:token` links, which must name go-fiber's port. `go/cmd/calendex-fiber/main.go`:

  ```go
  func withPort(getenv func(string) string) func(string) string {
      return func(key string) string {
          if key == "PORT" {
              return cmp.Or(getenv(key), defaultPort)
          }

          return getenv(key)
      }
  }
  ```

## What differs and why

- **Templates are not HTML templates outside Rails.** Rails renders the text mail through ERB with `.text.erb`. Phoenix avoids `~H` because HEEx escapes HTML, and a plain text mail must send `O'Brien & Co` exactly as typed (`phoenix/lib/mail/README.md`). Go avoids templ for the same reason. In both, the wording is copied byte for byte from the Rails locale (root C16).
- **Wire encodings differ, but the bytes a reader gets are the same.** Rails sends both parts 7 bit. Swoosh base64-encodes every attachment. Go writes the text part quoted-printable and the `.ics` base64. Base64 keeps the `.ics` CRLF line ends intact through any relay. The decoded octets and the `text/calendar; method=...` header match across builds.
- **How a test controls DTSTAMP.** Rails uses `Time.current`, and specs freeze time. Phoenix takes `now` as a fourth argument with a default (`Ics.build/4`), so tests need no clock stub. Go keeps `now func() time.Time` on the `Mailer`. Each build injects the clock in its own idiom.
- **Failure semantics.** When the booker's copy fails, Rails and Phoenix send no owner's copy, because Rails' `deliver_now` raises before the second message. Since wave 28 Go sends each copy from its own `booking_mail` job (`DeliverBooking(ctx, kind, booking, to)`), so each copy is retried alone and the booker's is never resent when only the owner's failed (`TestARetriedOwnerCopyNeverMailsTheBookerAgain` in `go/internal/booking/mailjob_test.go`). Go's owner copy says "No Google Meet link" only when the calendar insert was tried and failed (`MeetFailed`), not when no calendar is connected. Delivery is synchronous everywhere, so the calling job's retry policy decides what happens next (see `jobs-and-reminders.md`).
- **No standard iCalendar reader in any of the three ecosystems the tests use.** Each build carries a strict RFC 5545 reader in its test support, ported from the Rails one. The mail node §B tables are empty in all builds: the `.ics` builder was ported without a recorded bug.
- **Bugs around mail were in the shared contract suite, not the builds.** `bench` B1: the contract read the owner's newest mail and expected the magic link, but a booking notice landed first, so Rails failed. `bench` B2: the contract took the owner's link from one second earlier and, at 0 ms latency, picked up a link that `connect` had already spent, so Go failed. Lesson: mail sent from background jobs arrives in no fixed order, so a test must select a message by what it contains, not by when it arrived.
- **Phoenix uses gen_smtp's `:if_available` TLS and AUTH. Go never sends STARTTLS** and sends AUTH PLAIN only when `SMTP_URL` names a user. Both work against Mailpit, which offers neither, and they would behave differently against a real provider (root C3 rules that out).

## Exercises

1. **Add a DESCRIPTION line carrying the booker's answers (Phoenix).** Add an `answers` field to the `Calendex.Mail.Booking` struct and its `@type` in `phoenix/lib/mail/booking.ex`. Emit an escaped `DESCRIPTION:` line in `details/1` of `phoenix/lib/mail/ics.ex`. Fill the field in `Calendex.Booking.Views.mail` (`phoenix/lib/booking/views.ex`). Proof: a new test in `phoenix/test/mail/ics_test.exs` that reads the line back through `test/support/ical_reader.ex` and survives commas, semicolons and a newline in an answer.
2. **The same in Go.** Add `Answers map[string]string` to `mail.Booking` in `go/internal/mail/mail.go` and write the line in `buildICS` (`go/internal/mail/ics.go`), with keys sorted so the output stays deterministic. Proof: a new `TestICS...` in `go/internal/mail/ics_test.go` using `readICal`. The existing `TestICSEscapesAndFoldsText` must stay green.
3. **Send the owner's copy even when the booker's fails (Rails or Phoenix).** Go does since wave 28, one job per copy (`go/internal/booking/mailjob.go`). Port it to one build and record why this now differs from Rails' `deliver_now` (root C16): that difference is the lesson.
