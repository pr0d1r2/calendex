package connectagg

import (
	"bytes"
	"calendex/analytics/internal/answer"
	"errors"
	"math"
	"os"
	"path/filepath"
	"testing"
)

// remote is the Spark Connect server the parity test talks to.
// analytics/connect.sh run starts one and sets SPARK_REMOTE; the gate
// runs this package that way (analytics V1). A plain `go test` without
// a server fails here rather than skip: a skipped engine is not parity.
func remote(t *testing.T) string {
	t.Helper()

	r := os.Getenv("SPARK_REMOTE")
	if r == "" {
		t.Fatal("SPARK_REMOTE unset: run `bash analytics/connect.sh run go test ./...` from analytics/go's parent")
	}

	return r
}

func TestTinyMatchesExpected(t *testing.T) {
	tiny, err := filepath.Abs(filepath.Join("..", "..", "..", "fixtures", "tiny.parquet"))
	if err != nil {
		t.Fatal(err)
	}

	got, err := Run(t.Context(), remote(t), tiny)
	if err != nil {
		t.Fatal(err)
	}

	want, err := answer.ReadFile(filepath.Join("..", "..", "..", "fixtures", "expected.json"))
	if err != nil {
		t.Fatal(err)
	}

	gotText, _ := got.JSON()
	wantText, _ := want.JSON()

	if !bytes.Equal(gotText, wantText) {
		t.Errorf("connect:\n%s\nwant:\n%s", gotText, wantText)
	}
}

func TestMissingPathIsAnError(t *testing.T) {
	_, err := Run(t.Context(), remote(t), filepath.Join(t.TempDir(), "none.parquet"))
	if err == nil {
		t.Error("Run on a missing path: nil error")
	}
}

func TestBadRemoteIsAnError(t *testing.T) {
	_, err := Run(t.Context(), "not a url", "x.parquet")
	if err == nil {
		t.Error("Run with a bad remote: nil error")
	}
}

func TestCellsReadsNumbersAndTheMonth(t *testing.T) {
	got, month, err := cells([]any{int64(1), "2026-10", int32(3), float64(2), int64(6666)}, 5)
	if err != nil {
		t.Fatal(err)
	}

	if month != "2026-10" || got[0] != 1 || got[1] != 0 || got[2] != 3 || got[3] != 2 || got[4] != 6666 {
		t.Errorf("cells = %v, %q", got, month)
	}
}

func TestCellsRefusesWrongWidthAndTypes(t *testing.T) {
	for _, row := range [][]any{
		{int64(1)},
		{int64(1), 2.5},
		{int64(1), math.Inf(1)},
		{int64(1), true},
	} {
		_, _, err := cells(row, 2)
		if !errors.Is(err, ErrCell) {
			t.Errorf("cells(%v) err = %v, want ErrCell", row, err)
		}
	}
}
