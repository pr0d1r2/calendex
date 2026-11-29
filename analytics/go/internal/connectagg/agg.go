// Package connectagg is engine 4 (analytics §I): Go as a Spark Connect
// client. Go sends Spark SQL text over gRPC; the Spark server (its own
// JVM) reads the Parquet file from its own filesystem, plans and runs
// the job, and streams the small result back as Arrow batches. No row of
// the data set crosses into this process.
package connectagg

import (
	"calendex/analytics/internal/answer"
	"context"
	"embed"
	"errors"
	"fmt"
	"math"

	"github.com/apache/spark-connect-go/spark/sql"
)

//go:embed sql/*.sql
var queries embed.FS

// ErrCell is a result cell of a type or value the answer cannot hold.
var ErrCell = errors.New("connectagg: unexpected cell")

// query is one analytics §I query: its file, its column count, and how
// a row of cells lands in the answer.
type query struct {
	name  string
	width int
	add   func(out *answer.Answer, c []int64, month string)
}

// all lists the four queries; a function, as the gate allows no
// mutable package state.
func all() []query {
	return []query{
		{answer.Heatmap, 3, func(out *answer.Answer, c []int64, _ string) {
			out.Heatmap = append(out.Heatmap, answer.Heat{ISODOW: c[0], Hour: c[1], Bookings: c[2]})
		}},
		{answer.CancelRate, 5, func(out *answer.Answer, c []int64, month string) {
			out.CancelRate = append(out.CancelRate, answer.Cancel{
				EventTypeID: c[0], Month: month, Total: c[2], Cancelled: c[3], RateBP: c[4],
			})
		}},
		{answer.LeadTime, 4, func(out *answer.Answer, c []int64, _ string) {
			out.LeadTime = append(out.LeadTime, answer.Lead{EventTypeID: c[0], Bookings: c[1], P50: c[2], P95: c[3]})
		}},
		{answer.Reschedules, 2, func(out *answer.Answer, c []int64, _ string) {
			out.Reschedules = append(out.Reschedules, answer.Resched{Sequence: c[0], Bookings: c[1]})
		}},
	}
}

// Run answers the four queries over the Parquet file at path (a path the
// server can read) through the Spark Connect server at remote
// (sc://host:port).
func Run(ctx context.Context, remote, path string) (*answer.Answer, error) {
	spark, err := sql.NewSessionBuilder().Remote(remote).Build(ctx)
	if err != nil {
		return nil, fmt.Errorf("connectagg: session: %w", err)
	}

	defer func() { _ = spark.Stop() }()

	// A Connect session starts from the server's defaults; pin the zone
	// the queries assume rather than trust how the server was started.
	_, err = spark.Sql(ctx, "SET spark.sql.session.timeZone = UTC")
	if err != nil {
		return nil, fmt.Errorf("connectagg: session zone: %w", err)
	}

	bookings, err := spark.Read().Format("parquet").Load(path)
	if err != nil {
		return nil, fmt.Errorf("connectagg: read %s: %w", path, err)
	}

	err = bookings.CreateTempView(ctx, "bookings", true, false)
	if err != nil {
		return nil, fmt.Errorf("connectagg: view: %w", err)
	}

	out := &answer.Answer{}

	for _, q := range all() {
		err = q.run(ctx, spark, out)
		if err != nil {
			return nil, err
		}
	}

	out.Sort()

	return out, nil
}

func (q query) run(ctx context.Context, spark sql.SparkSession, out *answer.Answer) error {
	text, err := queries.ReadFile("sql/" + q.name + ".sql")
	if err != nil {
		return fmt.Errorf("connectagg: %w", err)
	}

	df, err := spark.Sql(ctx, string(text))
	if err != nil {
		return fmt.Errorf("connectagg: %s: %w", q.name, err)
	}

	rows, err := df.Collect(ctx)
	if err != nil {
		return fmt.Errorf("connectagg: %s: collect: %w", q.name, err)
	}

	for _, r := range rows {
		c, month, err := cells(r.Values(), q.width)
		if err != nil {
			return fmt.Errorf("%s: %w", q.name, err)
		}

		q.add(out, c, month)
	}

	return nil
}

// cells reads one result row of width columns: numbers as int64, and
// the one string column (q2's month) returned apart, its slot left 0.
func cells(values []any, width int) ([]int64, string, error) {
	if len(values) != width {
		return nil, "", fmt.Errorf("%w: %d columns, want %d", ErrCell, len(values), width)
	}

	out := make([]int64, width)
	month := ""

	for i, v := range values {
		if s, ok := v.(string); ok {
			month = s

			continue
		}

		n, ok := integer(v)
		if !ok {
			return nil, "", fmt.Errorf("%w: %T %v", ErrCell, v, v)
		}

		out[i] = n
	}

	return out, month, nil
}

// integer reads a Spark numeric cell: int / bigint come as int32 /
// int64; percentile_disc may answer a double holding a whole number.
func integer(v any) (int64, bool) {
	switch n := v.(type) {
	case int32:
		return int64(n), true
	case int64:
		return n, true
	case float64:
		if n != math.Trunc(n) || math.IsInf(n, 0) {
			return 0, false
		}

		return int64(n), true
	default:
		return 0, false
	}
}
