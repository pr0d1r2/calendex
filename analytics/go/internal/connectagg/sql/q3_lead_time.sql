-- Q3 in Spark SQL (analytics §I): percentile_disc is nearest rank, as in
-- PostgreSQL; percentile() and percentile_approx() are not.
SELECT event_type_id, count(*) AS bookings,
    percentile_disc(0.5) WITHIN GROUP (ORDER BY lead_s) AS p50_lead_s,
    percentile_disc(0.95) WITHIN GROUP (ORDER BY lead_s) AS p95_lead_s
FROM (
    SELECT event_type_id, unix_seconds(start_at) - unix_seconds(created_at) AS lead_s
    FROM bookings
)
GROUP BY 1
