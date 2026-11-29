-- Q2 in Spark SQL (analytics §I): `div` is integer division; `/` would
-- give a double.
SELECT event_type_id, month, count(*) AS total, count(cancelled_at) AS cancelled,
    count(cancelled_at) * 10000 div count(*) AS rate_bp
FROM (
    SELECT event_type_id, cancelled_at,
        date_format(from_utc_timestamp(start_at, 'Europe/Warsaw'), 'yyyy-MM') AS month
    FROM bookings
)
GROUP BY 1, 2
