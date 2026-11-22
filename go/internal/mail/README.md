# mail node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/mail/README.md` the
binding readings (root C16); this build follows every one of them. These
are the choices the Go stack made where neither said.

- API: `mail.New(mail.ConfigFromEnv(os.Getenv))` gives a `*Mailer`;
  `DeliverLogin(ctx, Login)` sends the magic link, `DeliverBooking(ctx,
  kind, Booking)` sends `Confirmation | Reschedule | Cancel | Reminder` to
  the booker, then the owner; `ICS(booking, method, sequence)` is the
  `.ics` text. Rails' single `deliver(kind, subject)` is two typed calls
  here, since Go has no union of `Login | Booking`; an unknown kind is
  still refused (`ErrKind`), as is a method other than REQUEST | CANCEL
  (`ErrMethod`).
- The config is read once by the caller (`cmd/calendex` wiring), not from
  a global: an unset or empty `CALENDEX_OWNER_EMAIL` | `SMTP_URL` takes the
  default. `SMTP_URL` without a port means port 25, as Action Mailer.
- `Booking.ID` is `int64` (the bigint key); `URL` and `MeetURL` are empty
  strings where Rails has `nil`. `TimeZone` is an IANA name; a zone the
  system cannot load is an error, and nothing is sent.
- One SMTP conversation per message with `net/smtp`, 30 s deadline, AUTH
  PLAIN only when the URL names a user, no STARTTLS (Mailpit has none). A
  failed QUIT after the server took the message is ignored, so a caller's
  job never retries and sends the mail twice. When the booker's copy fails
  the owner's is not sent, as Rails' `deliver_now` raises before it.
- Wire format: headers Date, From, To, Message-ID (`<random@calendex>`),
  Subject (RFC 2047 when not ASCII), MIME-Version. The text part is
  quoted-printable, the `invite.ics` part base64 (Rails sends both 7 bit):
  either way readers get the same octets, and base64 keeps the CRLF lines
  of the `.ics` byte for byte. The attachment type is
  `text/calendar; charset=UTF-8; method=...; name=invite.ics`.
- Templates are Go constants and string building, not templ: templ is for
  HTML and the mail is plain text only. The wording is the Rails locale's.
- Tests read every message back with the standard library (`net/mail`,
  `mime/multipart`) and the `.ics` with a strict RFC 5545 reader in
  `ics_test.go`: Go has no standard one either. SMTP is an in-process fake
  server in `smtp_test.go`; delivery was smoke-tested against the running
  Mailpit (SMTP 1025, API 8025).
