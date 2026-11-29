# Analytics: one question, four engines

This page is about the side research node `analytics`, not a product feature (root C14 keeps analytics out of the product; root T18, M8). It computes the same four booking reports over the same rows in four engines and checks that every engine prints the same bytes (`analytics:V1`, `analytics:V2`). The rows have the shape of root V12's `bookings` table. The four reports, defined once in the query table of `analytics/SPEC.md` §I:

- **q1_heatmap**: active bookings per owner-local ISO weekday and hour of `start_at` (owner zone `Europe/Warsaw`, root V4).
- **q2_cancel_rate**: per event type and owner-local month, total, cancelled, and the rate in basis points, rounded down.
- **q3_lead_time**: per event type, p50 and p95 of `start_at - created_at` in seconds, nearest rank.
- **q4_reschedules**: how many bookings have each `sequence` (reschedule count, root V7).

A Rails developer writes these as `group(...).count` on a model. Here they become SQL, a Go loop over a Parquet file, a PySpark DataFrame, and Spark SQL sent from Go to a Spark Connect server.

## Side by side

| concern | SQL | Go | PySpark | Go + Spark Connect |
|---|---|---|---|---|
| where the code is | `analytics/sql/q1_heatmap.sql` and siblings, run by `analytics/python/calendex_analytics/engine_sql.py` | `analytics/go/internal/parquetagg/agg.go`, `newPartial`, `isoWeekday`, `floorDiv` | `analytics/python/calendex_analytics/engine_pyspark.py`, `frames` | `analytics/go/internal/connectagg/agg.go`, `cells`, with Spark SQL in `analytics/go/internal/connectagg/sql/*.sql` |
| reads | table `bookings` in schema `s1m` (loaded from Parquet by `analytics/python/calendex_analytics/load_pg.py`) | the Parquet file, five columns, one row group at a time | the Parquet file, as a DataFrame | the Parquet file, read by the server JVM, never by Go |
| where the work runs | the PostgreSQL backend (plus parallel workers) | the `agg` process: one goroutine per CPU | a JVM that PySpark starts and drives over py4j | the Spark Connect server JVM; Go only sends a plan and receives the result |
| group by | `GROUP BY 1, 2` | Go maps keyed by small structs (`heatKey`, `monthKey`) | `groupBy("isodow", "hour").count()` | `GROUP BY 1, 2` in Spark SQL |
| owner time zone | `(start_at AT TIME ZONE 'UTC') AT TIME ZONE 'Europe/Warsaw'` | `time.UnixMicro(...).In(zone)` with the zone database embedded (`time/tzdata`) | `F.from_utc_timestamp("start_at", ...)` in a UTC session | `from_utc_timestamp(start_at, 'Europe/Warsaw')`, session zone pinned with `SET` |
| ISO weekday | `extract(isodow ...)` | `isoWeekday`: Go's Sunday is 0 | `F.weekday(local) + 1` (Monday = 0) | `weekday(local_start) + 1` |
| integer rate | `count(cancelled_at) * 10000 / count(*)` (bigint division) | `answer.Rate`, plain `int64` division | `F.expr("cancelled * 10000 div total")` | `div` |
| percentile | `percentile_disc(0.95) WITHIN GROUP (ORDER BY lead_s)` | sort the slice, take index `answer.Rank(95, n) - 1` | the same `percentile_disc` as SQL text in `F.expr` | the same `percentile_disc` |
| answer shape | `analytics/python/calendex_analytics/canonical.py`, `dumps` | `analytics/go/internal/answer/answer.go`, `JSON` | `canonical.dumps` | `JSON` in `analytics/go/internal/answer/answer.go` |
| parity test (`analytics:V1`) | `analytics/python/tests/engine_sql_test.py` | `analytics/go/internal/parquetagg/agg_test.go` | `analytics/python/tests/engine_pyspark_test.py` | `analytics/go/internal/connectagg/agg_test.go`, run under `analytics/connect.sh` |

## Rails → SQL

- In Rails the heatmap would be a scope plus `group` and `count`, with the time-zone arithmetic pushed into SQL anyway:

  ```ruby
  Booking.where(cancelled_at: nil)
         .group(Arel.sql("extract(isodow from (start_at at time zone 'UTC') at time zone 'Europe/Warsaw')"))
         .group(Arel.sql("extract(hour from (start_at at time zone 'UTC') at time zone 'Europe/Warsaw')"))
         .count
  ```

  The SQL engine is that query without the Ruby around it. `analytics/sql/q1_heatmap.sql`:

  ```sql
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
  ```

- `count(cancelled_at)` counts non-null values, which is how Rails' `where.not(cancelled_at: nil).count` becomes a column of the same `GROUP BY`. Integer division keeps the rate exact in every engine. `analytics/sql/q2_cancel_rate.sql`:

  ```sql
  count(*) AS total,
  count(cancelled_at) AS cancelled,
  count(cancelled_at) * 10000 / count(*) AS rate_bp
  ```

## Rails → Go

- There is no ORM and no database: the engine opens the Parquet file and reads only the columns its struct names. parquet-go matches struct tags to column names and skips the other 12 columns. `analytics/go/internal/parquetagg/agg.go`:

  ```go
  type row struct {
      EventTypeID int64  `parquet:"event_type_id"`
      StartAt     int64  `parquet:"start_at,timestamp(microsecond)"`
      CancelledAt *int64 `parquet:"cancelled_at,optional,timestamp(microsecond)"`
      Sequence    int32  `parquet:"sequence"`
      CreatedAt   int64  `parquet:"created_at,timestamp(microsecond)"`
  }
  ```

  A nullable column is a pointer: `nil` is SQL's `NULL`, as `nil` is in Ruby.

- `group(...).count` becomes incrementing a map entry per row. `(*partial).fold` in the same file:

  ```go
  local := time.UnixMicro(r.StartAt).In(zone)
  cancelled := r.CancelledAt != nil

  if !cancelled {
      p.heat[heatKey{isoWeekday(local), int64(local.Hour())}]++
  }

  key := monthKey{r.EventTypeID, local.Format(monthLayout)}
  ```

  `local.Format(monthLayout)` with `monthLayout = "2006-01"` is Go's date formatting: the layout is the reference date written the way you want it, not `%Y-%m`.

- Parallelism is explicit. Each worker goroutine folds whole row groups into its own `partial`, so no lock is needed; `merge` adds the partials at the end:

  ```go
  wg.Go(func() {
      for g := range work {
          if errs[w] == nil {
              errs[w] = parts[w].add(g, zone)
          }
      }
  })
  ```

## Rails → PySpark

- A DataFrame reads like an Active Record relation: each call returns a new lazy plan, and nothing runs until `collect()`, as nothing hits the database until a relation is loaded. `analytics/python/calendex_analytics/engine_pyspark.py`:

  ```python
  q2 = (
      bookings.groupBy("event_type_id", F.date_format(local, "yyyy-MM").alias("month"))
      .agg(F.count("*").alias("total"), F.count("cancelled_at").alias("cancelled"))
      .withColumn("rate_bp", F.expr("cancelled * 10000 div total"))
  )
  ```

- The session has to be told its time zone. Spark stores instants and renders them in the session zone, which defaults to the JVM's (the machine's), the way `Time.zone` defaults to `config.time_zone`. The session also keeps Spark's scratch files out of the working directory:

  ```python
  SparkSession.builder.master(master)
  .appName("calendex-analytics")
  .config("spark.sql.session.timeZone", "UTC")
  .config("spark.ui.enabled", "false")
  ```

## Rails → Go + Spark Connect

- This is the Go program as a database client again, except the "database" is a Spark server and the query is Spark SQL. Go never sees a booking row: it sends text over gRPC and gets back a few dozen result rows as Arrow batches. `Run` in `analytics/go/internal/connectagg/agg.go`:

  ```go
  bookings, err := spark.Read().Format("parquet").Load(path)
  if err != nil {
      return nil, fmt.Errorf("connectagg: read %s: %w", path, err)
  }

  err = bookings.CreateTempView(ctx, "bookings", true, false)
  ```

  `CreateTempView` is to Spark what a view or a CTE is to PostgreSQL: a name the next SQL text can use.

- The Spark SQL is close to PostgreSQL's but not the same dialect. `analytics/go/internal/connectagg/sql/q2_cancel_rate.sql`:

  ```sql
  SELECT event_type_id, month, count(*) AS total, count(cancelled_at) AS cancelled,
      count(cancelled_at) * 10000 div count(*) AS rate_bp
  ```

  Spark's `/` always returns a double; `div` is integer division. In PostgreSQL `/` on two bigints already divides as integers.

## What differs and why

- **Same answer, checked as bytes.** Every engine prints the canonical JSON of `analytics:V2`, and the gate compares it with `analytics/fixtures/expected.json`, worked by hand from `analytics/fixtures/tiny.json` (`analytics:V1`). The tiny rows sit on both 2026 DST changes in Warsaw and on month and year boundaries that exist only in local time. `analytics/run.sh` repeats the comparison on the 1M and 10M sets (`analytics:V4`); the 1M smoke run in `analytics/results/2026-11-29-smoke/` found all four equal.
- **Percentiles are where engines disagree by default.** PostgreSQL's `percentile_cont`, Spark's `percentile` and `percentile_approx`, and a naive Go `v[n*95/100]` all give different numbers. The node fixes nearest rank (`percentile_disc`), and Go computes the rank with integers, `answer.Rank`, so no float rounding moves it. The tiny set has even-sized groups, where interpolation and nearest rank differ.
- **Times.** The PostgreSQL columns are `timestamp(6) without time zone` holding UTC (root V4, root B6), so SQL first says "this is UTC" and then converts. The Parquet file stores instants (`isAdjustedToUTC`), so Spark reads them as instants and Go reads microseconds since the epoch. Writing them without the UTC flag would make Spark read wall-clock `TIMESTAMP_NTZ` values, and every zone conversion would shift.
- **Where the CPU goes.** SQL and Spark Connect do their work in another process (the PostgreSQL backend, the server JVM), so `run.sh` adds those processes to the measurement. PySpark pays for a JVM start on every run; Connect starts its JVM once. In the 1M smoke run Go took about 0.25 s, PostgreSQL 1.2 s, a warm Connect server 1.5 s and PySpark 6.6 s, most of it JVM start; whether the order holds at 10M is what the timed runs (`analytics` T5) are for.
- **analytics B1.** The Spark Connect server of nixpkgs' `spark` package (4.0.1, grpc-java 1.67.1) refused about one request in four from the Go client with `Encountered end-of-stream mid-frame`. The server now runs from PySpark's own 4.1.1 jars (grpc-java 1.76.0), the same Spark the PySpark engine uses, and the gate runs the Go client against it.
- **analytics B2.** A relative path sent over Spark Connect resolves against the server's working directory, not the client's, so `agg` makes it absolute first.

## Exercises

1. **Add a fifth query in all four engines.** Bookings per event type per owner-local hour of `created_at` (when people book, not when they meet). Add a row to the query table in `analytics/SPEC.md`, the answer to `analytics/fixtures/expected.json` by hand, then `analytics/sql/q5_booked_hour.sql`, a frame in `frames`, a field in `parquetagg`'s `partial`, and `analytics/go/internal/connectagg/sql/q5_booked_hour.sql`. Proof: `analytics-pytest` and `analytics-go-test` pass, and `analytics/run.sh 1m` reports every engine equal.
2. **Make Go's percentile streaming.** Lead times are whole seconds up to 90 days, so a counting array per event type (`[]int32` of 7 776 001 entries) replaces sorting a slice of every value. Change `answer` in `analytics/go/internal/parquetagg/agg.go`. Proof: the parity test still passes, and peak RSS at 10M in `run.sh` drops.
3. **Write q1 with the PySpark DataFrame API in Go.** Replace the SQL text of q1 in `connectagg` with spark-connect-go's DataFrame and `functions` calls. Proof: `analytics-go-test` passes; note which functions the Go client lacks compared with PySpark.
