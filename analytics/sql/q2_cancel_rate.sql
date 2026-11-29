-- Q2 (analytics §I): cancellation rate per event type per owner-local
-- month of start_at. rate_bp is basis points, integer division (floor),
-- so every engine agrees to the unit.
SELECT
    event_type_id,
    to_char((start_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Warsaw', 'YYYY-MM') AS month,
    count(*) AS total,
    count(cancelled_at) AS cancelled,
    count(cancelled_at) * 10000 / count(*) AS rate_bp
FROM bookings
GROUP BY 1, 2
ORDER BY 1, 2;
