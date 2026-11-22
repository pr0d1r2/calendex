# mail node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/mail/README.md` holds
the readings every build copies (root C16). This file records only what
the Phoenix build had to choose where Rails did not already fix it.

- Public API: `Calendex.Mail.deliver/2`, `booking_kinds/0`,
  `owner_email/0`, `ics/3`, and the two values callers build,
  `Calendex.Mail.Booking` and `Calendex.Mail.Login` (the only modules the
  Boundary exports). `ics/3` takes the method as the string `"REQUEST"` or
  `"CANCEL"`, as Rails does; `Calendex.Mail.Ics.build/4` takes DTSTAMP as
  a fourth argument so tests need no clock stub.
- Mail kinds are atoms: `:magic_link`, `:confirmation`, `:reschedule`,
  `:cancel`, `:reminder`. An unknown kind, or a kind with the wrong value
  (a `Booking` for `:magic_link`), raises `ArgumentError`.
- Delivery: Swoosh with its SMTP adapter over gen_smtp. A refused mail
  raises `Swoosh.DeliveryError` (Rails `deliver_now` raises too), so a
  caller's Oban job retries. TLS and AUTH are `:if_available`: Mailpit
  offers neither, so it gets plain SMTP; credentials in `SMTP_URL` are
  used when the server offers AUTH.
- Settings: `config/runtime.exs` reads `CALENDEX_OWNER_EMAIL` and
  `SMTP_URL` once at boot (defaults as in Rails); the relay is passed on
  every delivery, so the adapter in `config/test.exs` (Swoosh's test
  adapter) is the only thing tests change.
- Time zones: the `tz` package, passed explicitly
  (`DateTime.shift_zone!/3`), so no global time zone database is set for
  other nodes; Elixir's `Calendar.strftime/2` renders the Rails format
  (`%A %-d %B %Y, %H:%M`) with English names, as Rails' `en` locale does.
- Text: plain strings in the mail modules, not `~H`: HEEx escapes HTML,
  and a plain text mail must not (`O'Brien & Co <x@example.com>` goes out
  as typed). There is no Gettext: one locale, as in Rails.
- On the wire the `.ics` part is base64 (Swoosh encodes every attachment
  so), where Rails sends 7 bit; the decoded bytes, CRLF lines included,
  and the header `text/calendar; method=REQUEST|CANCEL` are the same.
  The text part is quoted-printable UTF-8.
- Tests read the `.ics` with a strict RFC 5545 reader ported from the
  Rails spec support (`test/support/ical_reader.ex`): Elixir has no
  standard one either. One test (`test/mail/mailer_test.exs`) sends over
  real SMTP to the running Mailpit and reads the message back through its
  HTTP API at `MAILPIT` (default `http://localhost:8025`), so a missing
  SMTP client or a mangled MIME part cannot hide behind the test adapter.
