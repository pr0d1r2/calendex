-- Bench seed (bench:C2, bench:T2): one file for any build's database, since
-- every build migrates its product tables to the same shape (root V12).
--
--   psql -v ON_ERROR_STOP=1 -d calendex_bench_<build> -f bench/seed.sql
--
-- Idempotent: it empties the product tables first and loads the same rows
-- again; job-queue tables (Solid Queue, Oban, River) and migration version
-- tables are never touched.
--
-- What it holds:
--   - the contract seed (bench/contract/README.md): `intro-30`, 30 minutes,
--     no questions, no buffers, no notice, 60 days ahead; weekly hours
--     Monday to Friday 09:00-17:00 in Europe/Warsaw; no date overrides;
--     no bookings in the contract week, the Monday of the week after next
--     (Warsaw date), which the suite and bench/race.js book in;
--   - two more event types, three in all (bench:C2);
--   - 200 bookings (bench:C2) on the three event types, ten a weekday in
--     the week before the contract week and the three weeks after it, all
--     in the future, never overlapping (the root V2 exclusion constraint
--     holds), each day keeping free slots for the suite's next-week check.
--     Tokens are SHA-256 hex of 256 random bits (root V9); the plain
--     tokens are never kept, so these bookings are reachable only through
--     /admin, as real ones are.
-- The calendar stays disconnected: `calendar_credentials` is emptied, as
-- its refresh token is encrypted by each stack's own mechanism (root V10).
--
-- Times are UTC `timestamp` (root V4): a Warsaw wall-clock time becomes
-- UTC through `AT TIME ZONE` twice.

\set ON_ERROR_STOP on

BEGIN;

TRUNCATE availability_rules, bookings, calendar_credentials, date_overrides,
  event_types, login_tokens RESTART IDENTITY;

INSERT INTO event_types
  (slug, name, duration_min, buffer_before_min, buffer_after_min,
   min_notice_min, horizon_days, questions, active, created_at, updated_at)
VALUES
  ('intro-30', 'Intro call', 30, 0, 0, 0, 60, '[]', true, now(), now()),
  ('quick-15', 'Quick question', 15, 0, 15, 120, 30,
   '[{"key": "topic", "label": "Topic", "required": true}]', true, now(), now()),
  ('deep-dive-45', 'Deep dive', 45, 0, 0, 1440, 60,
   '[{"key": "agenda", "label": "Agenda", "required": false}]', true, now(), now());

-- Weekday 0 is Sunday (availability README); Monday 1 .. Friday 5.
INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
SELECT d, '09:00', '17:00', now(), now() FROM generate_series(1, 5) AS d;

-- Ten bookings a weekday at 09:00 + k * 45 min (k = 0..9, the last ends by
-- 16:30): k mod 3 picks intro-30 [0, 30), quick-15 [0, 15) + 15 buffer
-- after, or deep-dive-45 [0, 45); each fits its 45-minute cell, so no two
-- buffered ranges overlap. Weeks: contract week - 7 days, + 7, + 14, + 21.
WITH contract AS (
  SELECT d - (extract(isodow FROM d)::int - 1) + 14 AS monday
  FROM (SELECT (now() AT TIME ZONE 'Europe/Warsaw')::date AS d) AS today
),
cell AS (
  SELECT row_number() OVER (ORDER BY w, day, k) AS n, w, day, k,
         (c.monday + w * 7 + day) + time '09:00' + k * interval '45 minutes' AS local_start
  FROM contract AS c,
       unnest(ARRAY[-1, 1, 2, 3]) AS w,
       generate_series(0, 4) AS day,
       generate_series(0, 9) AS k
),
typed AS (
  SELECT cell.*, e.id AS event_type_id, e.duration_min,
         e.buffer_before_min, e.buffer_after_min,
         (cell.local_start AT TIME ZONE 'Europe/Warsaw') AT TIME ZONE 'UTC' AS start_at
  FROM cell
  JOIN event_types AS e
    ON e.slug = (ARRAY['intro-30', 'quick-15', 'deep-dive-45'])[k % 3 + 1]
)
INSERT INTO bookings
  (event_type_id, start_at, end_at, buffer_before, buffer_after, name, email,
   answers, tz, token_sha256, google_event_id, meet_url, cancelled_at,
   sequence, created_at, updated_at)
SELECT event_type_id,
       start_at,
       start_at + duration_min * interval '1 minute',
       buffer_before_min * interval '1 minute',
       buffer_after_min * interval '1 minute',
       'Bench booker ' || n,
       'booker-' || n || '@example.com',
       CASE k % 3
         WHEN 1 THEN jsonb_build_object('topic', 'Question ' || n)
         WHEN 2 THEN jsonb_build_object('agenda', 'Agenda ' || n)
         ELSE '{}'::jsonb
       END,
       (ARRAY['Europe/Warsaw', 'Europe/London', 'America/New_York', 'Asia/Tokyo'])[n % 4 + 1],
       encode(sha256(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid())), 'hex'),
       NULL, NULL, NULL, 0, now(), now()
FROM typed;

COMMIT;
