# mail pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent. Phoenix and Go copy them so the three builds
send the same mail.

- One message per recipient: the booker and the owner each get their own.
- Plain text only, no HTML part. From is the owner's address.
- Delivery is synchronous; callers send from their own job or request.
  A caller may name the recipients (Rails `Mailing.deliver(kind, mail,
  to: [:owner])`), so a retried job sends only the copies not sent yet
  (root V6). `Mailing::FAILURES` lists what an SMTP or network failure
  raises, for the caller's retry.
- Times show in the booker's `tz` in both copies, as
  `Monday 7 December 2026, 10:00-10:30 (Europe/Warsaw)`.
- Only the booker's copy carries the `/b/:token` link, and only when the
  caller still holds the raw token. The owner's copy never does.
- No Meet link (root V6): the owner's copy says "No Google Meet link: the
  calendar event was not created."; the booker's copy omits the Meet line.
- `.ics`: attachment `invite.ics`, type `text/calendar; method=REQUEST` or
  `CANCEL`; UID is the bare booking id; PRODID `-//calendex//calendex//EN`;
  STATUS CONFIRMED or CANCELLED; LOCATION is the Meet link; ATTENDEE with a
  quoted CN and RSVP=TRUE; ORGANIZER `mailto:` the owner; DTSTAMP is now.
  The caller owns SEQUENCE (+1 on reschedule). The reminder has no `.ics`.
- Tests read the `.ics` with a strict RFC 5545 reader (CRLF, 75-octet lines,
  unfolding, nesting, escaping): Ruby has no standard one.
- Defaults: `CALENDEX_OWNER_EMAIL` = `owner@example.com`, `SMTP_URL` =
  `smtp://localhost:1025`.
