-- Q4 (analytics §I): how many times bookings were rescheduled; sequence
-- counts reschedules (root V7).
SELECT sequence, count(*) AS bookings
FROM bookings
GROUP BY 1
ORDER BY 1;
