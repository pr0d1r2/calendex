# HTTP contract suite

The one definition of "this build serves the root §I contract" (bench:T1,
bench:V1, root V1). It runs unchanged against any build: it reads only
`TARGET` and never branches per build (bench:C1).

```sh
bench/run-contract.sh rails      # TARGET=http://localhost:3101
bench/run-contract.sh phoenix    # TARGET=http://localhost:3102
bench/run-contract.sh go         # TARGET=http://localhost:3103
bench/run-contract.sh go-fiber   # TARGET=http://localhost:3104
k6 run -e TARGET=http://localhost:3101 bench/contract/contract.js
```

One VU, one iteration, threshold `checks: rate==1`: one failed check makes
k6 exit 99. A thrown error counts as a failed check. When `/up` is not 200
the suite stops after that one red check.

## Seed it assumes

The build's database must hold, before the run:

- an active event type with slug `intro-30`: 30 minutes, no required
  questions, no buffers, minimum notice under 7 days, horizon of 21 days
  or more;
- weekly availability Monday to Friday, 09:00 to 17:00, `Europe/Warsaw`
  (`CALENDEX_TIME_ZONE=Europe/Warsaw`);
- no date overrides and no bookings in the week the suite uses, the Monday
  of the week after next. The fake Google's busy times (`freebusy.json`,
  the same every week) only take slots off the page; the suite books
  slots the page shows. A seed loaded before Monday 00:00 Warsaw and a
  suite run after it disagree on the week (`bench/bench.sh` stops such a
  build, bench B14);
- `CALENDEX_OWNER_EMAIL` equal to the suite's `OWNER_EMAIL`
  (default `owner@example.com`).

The suite books, reschedules and cancels in that week, and cancels what it
booked before it ends, so it can run again.

## Services it depends on

- Mailpit's HTTP API at `MAILPIT` (default `http://localhost:8025`):
  `GET /api/v1/messages` and `GET /api/v1/message/{ID}`. The magic link and
  the booker's confirmation are read there, so the build's `SMTP_URL` must
  point at the same Mailpit (root C7) and its job runner must be running.
- The fake Google (root C5), as the build's `GOOGLE_*` settings name it.

## Environment

| variable      | default                 | meaning                          |
|---------------|-------------------------|----------------------------------|
| `TARGET`      | `http://localhost:3101` | base URL of the build under test |
| `MAILPIT`     | `http://localhost:8025` | Mailpit HTTP API                 |
| `OWNER_EMAIL` | `owner@example.com`     | the build's owner email          |

## What it checks

Grouped as in root §I:

- `GET /up` is 200; `GET /` links `intro-30`.
- Slot page `/intro-30?week=&tz=`: `<button id="slot-<unix>">` buttons, each
  inside the seed's availability on the 30-minute grid and inside the 7 days
  from `week`; the next `week` moves 7 days; another `tz` keeps the same
  slot ids.
- `POST /intro-30/bookings` with `start_at`, `tz`, `name`, `email`: 303 to
  `/b/:token`, 409 for a taken slot, 422 for an invalid email; the
  confirmation mail reaches the booker.
- `/b/:token` confirmation, `/b/:token/reschedule` (page, 409, 303) and
  `/b/:token/cancel` (303).
- `/admin` and each `/admin/*` page redirect to `/login` without a session
  and are 200 with one; `POST /login` answers the same for the owner's and
  any other email, mails only the owner; the magic link gives a session and
  303 `/admin`, once; `POST /logout` ends the session.
- A cancelled booking is never moved (root V9): its reschedule page and a
  reschedule POST answer 303 `/b/:token`, and its page is unchanged.
- CSRF (root V11): booking, cancel and logout POSTs without a token are
  refused with a 4xx and change nothing. With the owner signed in, the
  `/admin/overrides` form and `POST /logout` with a forged token (every
  hidden field named for a token and `X-CSRF-Token` replaced) answer 403;
  no override is stored and the session stays.

## How it sends CSRF tokens

Root §I names no token field, so the suite does what a browser does: it
replays every hidden input of the page's form for that action (else of the
page's first POST form) and sends the page's `<meta name="csrf-token">`, if
any, as `X-CSRF-Token`, with the session cookie. A build passes when its
pages carry the token one of those two ways.
