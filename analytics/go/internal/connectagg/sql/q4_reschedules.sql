-- Q4 in Spark SQL (analytics §I).
SELECT sequence, count(*) AS bookings
FROM bookings
GROUP BY 1
