-- Q3 (analytics §I): booking lead time (created_at -> start_at, whole
-- seconds) per event type, p50 and p95 by nearest rank:
-- percentile_disc, never percentile_cont, which interpolates.
SELECT
    event_type_id,
    count(*) AS bookings,
    percentile_disc(0.5) WITHIN GROUP (ORDER BY lead_s) AS p50_lead_s,
    percentile_disc(0.95) WITHIN GROUP (ORDER BY lead_s) AS p95_lead_s
FROM (
    SELECT event_type_id, floor(extract(epoch FROM start_at - created_at))::bigint AS lead_s
    FROM bookings
) AS leads
GROUP BY 1
ORDER BY 1;
