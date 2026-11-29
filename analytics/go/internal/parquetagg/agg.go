// Package parquetagg is engine 2 (analytics §I): plain Go over Parquet,
// no Spark. It streams the file one row group at a time, reading only
// the five columns the queries need, on one worker per CPU; each worker
// keeps partial counts, and the partials merge at the end, the same
// partial/final split Spark plans for a groupBy.
package parquetagg

import (
	"calendex/analytics/internal/answer"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"runtime"
	"slices"
	"sync"
	"time"

	// Embeds the zone database, so Europe/Warsaw resolves without the
	// host's zoneinfo.
	_ "time/tzdata"

	"github.com/parquet-go/parquet-go"
)

// OwnerZone is the owner's time zone the queries bucket by.
const OwnerZone = "Europe/Warsaw"

const (
	batch       = 4096
	microsPerS  = 1_000_000
	isoSunday   = 7
	p50, p95    = 50, 95
	monthLayout = "2006-01"
)

// row holds the columns the queries read; parquet-go projects the file's
// 17 columns down to these by name.
type row struct {
	EventTypeID int64  `parquet:"event_type_id"`
	StartAt     int64  `parquet:"start_at,timestamp(microsecond)"`
	CancelledAt *int64 `parquet:"cancelled_at,optional,timestamp(microsecond)"`
	Sequence    int32  `parquet:"sequence"`
	CreatedAt   int64  `parquet:"created_at,timestamp(microsecond)"`
}

type heatKey struct{ dow, hour int64 }

type monthKey struct {
	eventType int64
	month     string
}

type cancelCount struct{ total, cancelled int64 }

// partial is one worker's running state.
type partial struct {
	heat    map[heatKey]int64
	cancel  map[monthKey]cancelCount
	leads   map[int64][]int32
	resched map[int64]int64
}

func newPartial() *partial {
	return &partial{
		heat:    map[heatKey]int64{},
		cancel:  map[monthKey]cancelCount{},
		leads:   map[int64][]int32{},
		resched: map[int64]int64{},
	}
}

// Run answers the four queries over the Parquet file at path with
// workers goroutines (0 = GOMAXPROCS).
func Run(ctx context.Context, path string, workers int) (*answer.Answer, error) {
	zone, err := time.LoadLocation(OwnerZone)
	if err != nil {
		return nil, fmt.Errorf("parquetagg: zone: %w", err)
	}

	f, err := os.Open(path) //nolint:gosec // the data set the caller names
	if err != nil {
		return nil, fmt.Errorf("parquetagg: %w", err)
	}

	defer func() { _ = f.Close() }()

	info, err := f.Stat()
	if err != nil {
		return nil, fmt.Errorf("parquetagg: %w", err)
	}

	file, err := parquet.OpenFile(f, info.Size())
	if err != nil {
		return nil, fmt.Errorf("parquetagg: open %s: %w", path, err)
	}

	if workers <= 0 {
		workers = runtime.GOMAXPROCS(0)
	}

	parts, err := scan(ctx, file.RowGroups(), workers, zone)
	if err != nil {
		return nil, err
	}

	return merge(parts).answer(), nil
}

// scan fans the row groups out to workers and returns their partials.
func scan(ctx context.Context, groups []parquet.RowGroup, workers int, zone *time.Location) ([]*partial, error) {
	work := make(chan parquet.RowGroup)
	parts := make([]*partial, workers)
	errs := make([]error, workers, workers+1)

	var wg sync.WaitGroup

	for w := range workers {
		parts[w] = newPartial()

		wg.Go(func() {
			for g := range work {
				if errs[w] == nil {
					errs[w] = parts[w].add(g, zone)
				}
			}
		})
	}

	for _, g := range groups {
		if ctx.Err() != nil {
			break
		}

		work <- g
	}

	close(work)
	wg.Wait()

	err := errors.Join(append(errs, ctx.Err())...)
	if err != nil {
		return nil, fmt.Errorf("parquetagg: %w", err)
	}

	return parts, nil
}

// add folds one row group into p.
func (p *partial) add(group parquet.RowGroup, zone *time.Location) error {
	reader := parquet.NewGenericRowGroupReader[row](group)
	defer func() { _ = reader.Close() }()

	rows := make([]row, batch)

	for {
		n, err := reader.Read(rows)
		for i := range n {
			p.fold(&rows[i], zone)
		}

		if errors.Is(err, io.EOF) {
			return nil
		}

		if err != nil {
			return fmt.Errorf("read row group: %w", err)
		}
	}
}

func (p *partial) fold(r *row, zone *time.Location) {
	local := time.UnixMicro(r.StartAt).In(zone)
	cancelled := r.CancelledAt != nil

	if !cancelled {
		p.heat[heatKey{isoWeekday(local), int64(local.Hour())}]++
	}

	key := monthKey{r.EventTypeID, local.Format(monthLayout)}
	c := p.cancel[key]
	c.total++

	if cancelled {
		c.cancelled++
	}

	p.cancel[key] = c
	// Whole seconds, floored per side as Spark's unix_seconds does.
	lead := floorDiv(r.StartAt, microsPerS) - floorDiv(r.CreatedAt, microsPerS)
	//nolint:gosec // leads stay below 2^31 s: the generator caps them at 90 days (analytics C3)
	p.leads[r.EventTypeID] = append(p.leads[r.EventTypeID], int32(lead))
	p.resched[int64(r.Sequence)]++
}

// isoWeekday maps Go's Sunday = 0 to ISO's Sunday = 7.
func isoWeekday(t time.Time) int64 {
	if d := t.Weekday(); d != time.Sunday {
		return int64(d)
	}

	return isoSunday
}

func floorDiv(a, b int64) int64 {
	q := a / b
	if a%b != 0 && (a < 0) != (b < 0) {
		q--
	}

	return q
}

// merge sums the partials into one.
func merge(parts []*partial) *partial {
	all := newPartial()

	for _, p := range parts {
		for k, v := range p.heat {
			all.heat[k] += v
		}

		for k, v := range p.cancel {
			c := all.cancel[k]
			all.cancel[k] = cancelCount{c.total + v.total, c.cancelled + v.cancelled}
		}

		for k, v := range p.leads {
			all.leads[k] = append(all.leads[k], v...)
		}

		for k, v := range p.resched {
			all.resched[k] += v
		}
	}

	return all
}

// answer turns the merged counts into sorted result rows.
func (p *partial) answer() *answer.Answer {
	out := &answer.Answer{}

	for k, v := range p.heat {
		out.Heatmap = append(out.Heatmap, answer.Heat{ISODOW: k.dow, Hour: k.hour, Bookings: v})
	}

	for k, v := range p.cancel {
		out.CancelRate = append(out.CancelRate, answer.Cancel{
			EventTypeID: k.eventType, Month: k.month, Total: v.total, Cancelled: v.cancelled,
			RateBP: answer.Rate(v.cancelled, v.total),
		})
	}

	for k, v := range p.leads {
		slices.Sort(v)
		n := int64(len(v))
		out.LeadTime = append(out.LeadTime, answer.Lead{
			EventTypeID: k, Bookings: n,
			P50: int64(v[answer.Rank(p50, n)-1]), P95: int64(v[answer.Rank(p95, n)-1]),
		})
	}

	for k, v := range p.resched {
		out.Reschedules = append(out.Reschedules, answer.Resched{Sequence: k, Bookings: v})
	}

	out.Sort()

	return out
}
