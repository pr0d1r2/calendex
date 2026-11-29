package parquetagg

import (
	"bytes"
	"calendex/analytics/internal/answer"
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"
)

const (
	tiny     = "../../../fixtures/tiny.parquet"
	expected = "../../../fixtures/expected.json"
)

func want(t *testing.T) []byte {
	t.Helper()

	a, err := answer.ReadFile(expected)
	if err != nil {
		t.Fatal(err)
	}

	text, err := a.JSON()
	if err != nil {
		t.Fatal(err)
	}

	return text
}

// analytics V1: the tiny set answers exactly as expected.json, whatever
// the worker count (one worker, or more workers than row groups).
func TestTinyMatchesExpected(t *testing.T) {
	for _, workers := range []int{0, 1, 4} {
		got, err := Run(t.Context(), tiny, workers)
		if err != nil {
			t.Fatal(err)
		}

		text, err := got.JSON()
		if err != nil {
			t.Fatal(err)
		}

		if !bytes.Equal(text, want(t)) {
			t.Errorf("workers %d:\n%s\nwant:\n%s", workers, text, want(t))
		}
	}
}

func TestMissingFile(t *testing.T) {
	_, err := Run(t.Context(), filepath.Join(t.TempDir(), "none.parquet"), 1)
	if err == nil {
		t.Error("Run on a missing file: nil error")
	}
}

func TestNotParquet(t *testing.T) {
	path := filepath.Join(t.TempDir(), "x.parquet")

	err := os.WriteFile(path, []byte("not parquet"), 0o600)
	if err != nil {
		t.Fatal(err)
	}

	_, err = Run(t.Context(), path, 1)
	if err == nil {
		t.Error("Run on a non-Parquet file: nil error")
	}
}

func TestCancelledContext(t *testing.T) {
	ctx, cancel := context.WithCancel(t.Context())
	cancel()

	_, err := Run(ctx, tiny, 1)
	if err == nil {
		t.Error("Run with a cancelled context: nil error")
	}
}

func TestISOWeekdayPutsSundayLast(t *testing.T) {
	sunday := time.Date(2026, 11, 29, 12, 0, 0, 0, time.UTC)
	if got := isoWeekday(sunday); got != 7 {
		t.Errorf("Sunday = %d", got)
	}

	if got := isoWeekday(sunday.AddDate(0, 0, 1)); got != 1 {
		t.Errorf("Monday = %d", got)
	}
}

func TestFloorDivRoundsDown(t *testing.T) {
	for _, c := range []struct{ a, b, want int64 }{{7, 2, 3}, {-7, 2, -4}, {-6, 2, -3}, {0, 5, 0}} {
		if got := floorDiv(c.a, c.b); got != c.want {
			t.Errorf("floorDiv(%d, %d) = %d", c.a, c.b, got)
		}
	}
}
