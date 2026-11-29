// Package answer is the one result shape every analytics engine prints
// (analytics V1, V2): the four queries of analytics §I as sorted rows,
// rendered as the same JSON text as calendex_analytics.canonical.dumps.
package answer

import (
	"bytes"
	"cmp"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"slices"
)

// The query ids, in print order (analytics §I).
const (
	Heatmap     = "q1_heatmap"
	CancelRate  = "q2_cancel_rate"
	LeadTime    = "q3_lead_time"
	Reschedules = "q4_reschedules"
)

// Q2 counts per 10 000 (basis points); Rank's percentages are whole.
const (
	basisPoints = 10000
	hundred     = 100
)

// ErrShape is an answer file whose rows do not fit the four queries.
var ErrShape = errors.New("answer: bad shape")

// Heat is one Q1 cell: active bookings on an owner-local ISO weekday
// (Monday = 1) and hour.
type Heat struct {
	ISODOW   int64
	Hour     int64
	Bookings int64
}

// Cancel is one Q2 row: an event type's bookings in one owner-local
// month (YYYY-MM), how many were cancelled, and the rate in basis points
// (integer division).
type Cancel struct {
	EventTypeID int64
	Month       string
	Total       int64
	Cancelled   int64
	RateBP      int64
}

// Lead is one Q3 row: an event type's bookings and nearest-rank p50 and
// p95 of whole-second lead time.
type Lead struct {
	EventTypeID int64
	Bookings    int64
	P50         int64
	P95         int64
}

// Resched is one Q4 row: bookings rescheduled Sequence times.
type Resched struct {
	Sequence int64
	Bookings int64
}

// Answer holds the four results.
type Answer struct {
	Heatmap     []Heat
	CancelRate  []Cancel
	LeadTime    []Lead
	Reschedules []Resched
}

// Sort puts every result in key order, the order JSON prints.
func (a *Answer) Sort() {
	slices.SortFunc(a.Heatmap, func(x, y Heat) int {
		return cmp.Or(cmp.Compare(x.ISODOW, y.ISODOW), cmp.Compare(x.Hour, y.Hour))
	})
	slices.SortFunc(a.CancelRate, func(x, y Cancel) int {
		return cmp.Or(cmp.Compare(x.EventTypeID, y.EventTypeID), cmp.Compare(x.Month, y.Month))
	})
	slices.SortFunc(a.LeadTime, func(x, y Lead) int { return cmp.Compare(x.EventTypeID, y.EventTypeID) })
	slices.SortFunc(a.Reschedules, func(x, y Resched) int { return cmp.Compare(x.Sequence, y.Sequence) })
}

// JSON renders the canonical text: one query per line, rows compact.
func (a *Answer) JSON() ([]byte, error) {
	a.Sort()

	tables := a.tables()

	var out bytes.Buffer

	out.WriteString("{\n")

	for i, q := range tables {
		rows, err := json.Marshal(q.rows)
		if err != nil {
			return nil, fmt.Errorf("answer: %s: %w", q.name, err)
		}

		sep := ",\n"
		if i == len(tables)-1 {
			sep = "\n"
		}

		fmt.Fprintf(&out, "  %q: %s%s", q.name, rows, sep)
	}

	out.WriteString("}\n")

	return out.Bytes(), nil
}

// table is one query's id and rows as JSON cells.
type table struct {
	name string
	rows [][]any
}

func (a *Answer) tables() []table {
	return []table{
		{Heatmap, cells(a.Heatmap, func(r Heat) []any { return []any{r.ISODOW, r.Hour, r.Bookings} })},
		{CancelRate, cells(a.CancelRate, func(r Cancel) []any {
			return []any{r.EventTypeID, r.Month, r.Total, r.Cancelled, r.RateBP}
		})},
		{LeadTime, cells(a.LeadTime, func(r Lead) []any { return []any{r.EventTypeID, r.Bookings, r.P50, r.P95} })},
		{Reschedules, cells(a.Reschedules, func(r Resched) []any { return []any{r.Sequence, r.Bookings} })},
	}
}

func cells[T any](rows []T, row func(T) []any) [][]any {
	out := make([][]any, 0, len(rows))
	for _, r := range rows {
		out = append(out, row(r))
	}

	return out
}

// Parse reads an answer in the canonical JSON shape, such as
// analytics/fixtures/expected.json; other keys are ignored.
func Parse(data []byte) (*Answer, error) {
	var top map[string]json.RawMessage

	err := json.Unmarshal(data, &top)
	if err != nil {
		return nil, fmt.Errorf("answer: %w", err)
	}

	out := &Answer{}

	err = errors.Join(
		parseRows(top[Heatmap], func(h *Heat) []any { return []any{&h.ISODOW, &h.Hour, &h.Bookings} }, &out.Heatmap),
		parseRows(top[CancelRate], func(c *Cancel) []any {
			return []any{&c.EventTypeID, &c.Month, &c.Total, &c.Cancelled, &c.RateBP}
		}, &out.CancelRate),
		parseRows(top[LeadTime], func(l *Lead) []any { return []any{&l.EventTypeID, &l.Bookings, &l.P50, &l.P95} },
			&out.LeadTime),
		parseRows(top[Reschedules], func(s *Resched) []any { return []any{&s.Sequence, &s.Bookings} }, &out.Reschedules),
	)
	if err != nil {
		return nil, err
	}

	out.Sort()

	return out, nil
}

// parseRows decodes text (a JSON list of rows, or nothing) into into;
// fields names where each cell of a row goes.
func parseRows[T any](text json.RawMessage, fields func(*T) []any, into *[]T) error {
	if text == nil {
		return nil
	}

	var rows [][]json.RawMessage

	err := json.Unmarshal(text, &rows)
	if err != nil {
		return fmt.Errorf("%w: %w", ErrShape, err)
	}

	for _, r := range rows {
		var row T

		ptrs := fields(&row)
		if len(r) != len(ptrs) {
			return fmt.Errorf("%w: %d cells, want %d", ErrShape, len(r), len(ptrs))
		}

		for i, c := range r {
			err = json.Unmarshal(c, ptrs[i])
			if err != nil {
				return fmt.Errorf("%w: cell %s: %w", ErrShape, c, err)
			}
		}

		*into = append(*into, row)
	}

	return nil
}

// ReadFile parses the answer file at path.
func ReadFile(path string) (*Answer, error) {
	data, err := os.ReadFile(path) //nolint:gosec // a fixture or result path the caller names
	if err != nil {
		return nil, fmt.Errorf("answer: %w", err)
	}

	return Parse(data)
}

// Rate is Q2's rate: cancelled per 10 000, rounded down.
func Rate(cancelled, total int64) int64 {
	return cancelled * basisPoints / total
}

// Rank is the 1-based nearest rank of percentile pct (in whole percent)
// among n sorted values: ceil(pct * n / 100), in integers so no float
// rounds it.
func Rank(pct, n int64) int64 {
	return (pct*n + hundred - 1) / hundred
}
