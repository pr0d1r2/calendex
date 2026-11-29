-- Q1 (analytics §I): active bookings per owner-local ISO weekday x hour.
-- start_at is UTC without a zone: AT TIME ZONE 'UTC' makes it a
-- timestamptz, the second AT TIME ZONE turns that into Warsaw wall time.
SELECT
    extract(isodow FROM local_start)::int AS isodow,
    extract(hour FROM local_start)::int AS hour,
    count(*) AS bookings
FROM (
    SELECT (start_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Warsaw' AS local_start
    FROM bookings
    WHERE cancelled_at IS NULL
) AS active
GROUP BY 1, 2
ORDER BY 1, 2;
