-- Q1 in Spark SQL (analytics §I). The session zone is UTC, so
-- from_utc_timestamp gives Warsaw wall time; weekday() is Monday = 0.
SELECT weekday(local_start) + 1 AS isodow, hour(local_start) AS hour, count(*) AS bookings
FROM (
    SELECT from_utc_timestamp(start_at, 'Europe/Warsaw') AS local_start
    FROM bookings
    WHERE cancelled_at IS NULL
)
GROUP BY 1, 2
