package answer

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// Expected reads analytics/fixtures/expected.json for the engine tests.
func expected(t *testing.T) *Answer {
	t.Helper()

	a, err := ReadFile(filepath.Join("..", "..", "..", "fixtures", "expected.json"))
	if err != nil {
		t.Fatal(err)
	}

	return a
}

func TestReadFileMissing(t *testing.T) {
	_, err := ReadFile(filepath.Join(t.TempDir(), "none.json"))
	if !errors.Is(err, os.ErrNotExist) {
		t.Errorf("err = %v", err)
	}
}

func TestParseReadsTheFixture(t *testing.T) {
	a := expected(t)

	if len(a.Heatmap) != 7 || len(a.CancelRate) != 9 || len(a.LeadTime) != 3 || len(a.Reschedules) != 4 {
		t.Fatalf("rows: %+v", a)
	}

	if got := a.CancelRate[2]; got != (Cancel{1, "2026-10", 3, 2, 6666}) {
		t.Errorf("q2 row 3 = %+v", got)
	}
}

// The canonical text is the same bytes calendex_analytics.canonical.dumps
// prints (analytics V2); this is that text for the fixture.
func TestJSONIsTheCanonicalText(t *testing.T) {
	got, err := expected(t).JSON()
	if err != nil {
		t.Fatal(err)
	}

	want := "{\n" +
		`  "q1_heatmap": [[1,10,1],[3,10,2],[5,0,1],[7,0,1],[7,1,1],[7,2,2],[7,3,2]],` + "\n" +
		`  "q2_cancel_rate": [[1,"2026-02",1,0,0],[1,"2026-03",2,0,0],[1,"2026-10",3,2,6666],` +
		`[2,"2026-07",2,1,5000],[2,"2026-11",2,1,5000],[3,"2026-03",1,0,0],[3,"2026-05",1,0,0],` +
		`[3,"2026-10",1,0,0],[3,"2027-01",1,0,0]],` + "\n" +
		`  "q3_lead_time": [[1,6,3600,172800],[2,4,200,400],[3,4,16,30]],` + "\n" +
		`  "q4_reschedules": [[0,10],[1,2],[2,1],[3,1]]` + "\n" +
		"}\n"
	if string(got) != want {
		t.Errorf("JSON:\n%s\nwant:\n%s", got, want)
	}
}

func TestEmptyAnswerPrintsEmptyLists(t *testing.T) {
	got, err := (&Answer{}).JSON()
	if err != nil {
		t.Fatal(err)
	}

	if !strings.Contains(string(got), `"q1_heatmap": [],`) {
		t.Errorf("JSON = %s", got)
	}
}

func TestSortOrdersByKey(t *testing.T) {
	const jan = "2026-01"

	a := &Answer{
		Heatmap:     []Heat{{7, 1, 1}, {1, 9, 1}, {1, 8, 1}},
		CancelRate:  []Cancel{{2, jan, 1, 0, 0}, {1, "2026-02", 1, 0, 0}, {1, jan, 1, 0, 0}},
		LeadTime:    []Lead{{3, 1, 1, 1}, {1, 1, 1, 1}},
		Reschedules: []Resched{{2, 1}, {0, 1}},
	}
	a.Sort()

	if a.Heatmap[0] != (Heat{1, 8, 1}) || a.CancelRate[0].Month != jan || a.CancelRate[2].EventTypeID != 2 ||
		a.LeadTime[0].EventTypeID != 1 || a.Reschedules[0].Sequence != 0 {
		t.Errorf("sorted: %+v", a)
	}
}

func TestParseRefusesBadShapes(t *testing.T) {
	for _, bad := range []string{
		`{`,
		`{"q1_heatmap": [[1, 2]]}`,
		`{"q2_cancel_rate": [[1, 2, 3, 4, 5]]}`,
		`{"q3_lead_time": [[1, 2, 3]]}`,
		`{"q4_reschedules": [["x", 1]]}`,
	} {
		_, err := Parse([]byte(bad))
		if err == nil {
			t.Errorf("Parse(%s) = nil error", bad)
		}
	}

	_, err := Parse([]byte(`{"q4_reschedules": [[1]]}`))
	if !errors.Is(err, ErrShape) {
		t.Errorf("err = %v, want ErrShape", err)
	}
}

func TestRankIsNearestRank(t *testing.T) {
	for _, c := range []struct{ pct, n, want int64 }{
		{50, 1, 1},
		{50, 4, 2},
		{50, 5, 3},
		{50, 6, 3},
		{95, 1, 1},
		{95, 4, 4},
		{95, 20, 19},
		{95, 21, 20},
		{95, 100, 95},
		{95, 101, 96},
	} {
		if got := Rank(c.pct, c.n); got != c.want {
			t.Errorf("Rank(%d, %d) = %d, want %d", c.pct, c.n, got, c.want)
		}
	}
}

func TestRateFloors(t *testing.T) {
	if got := Rate(2, 3); got != 6666 {
		t.Errorf("Rate(2, 3) = %d", got)
	}

	if got := Rate(1, 3); got != 3333 {
		t.Errorf("Rate(1, 3) = %d", got)
	}
}
