package slots

import (
	"calendex/internal/availability"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"testing"
	"time"
)

// Test words goconst wants named.
const (
	warsaw = "Europe/Warsaw"
	at0900 = "09:00"
	at1000 = "10:00"
)

// fixture is one shared case of fixtures/slots/*.json (slots V3), as the
// rails slots README lays it out.
//
//nolint:tagliatelle // the shared fixtures are snake_case (rails slots README), read unchanged.
type fixture struct {
	Name      string `json:"name"`
	TimeZone  string `json:"time_zone"`
	EventType struct {
		DurationMin     int `json:"duration_min"`
		BufferBeforeMin int `json:"buffer_before_min"`
		BufferAfterMin  int `json:"buffer_after_min"`
		MinNoticeMin    int `json:"min_notice_min"`
		HorizonDays     int `json:"horizon_days"`
	} `json:"event_type"`
	Weekly []struct {
		Weekday   time.Weekday `json:"weekday"`
		StartTime string       `json:"start_time"`
		EndTime   string       `json:"end_time"`
	} `json:"weekly"`
	Overrides []struct {
		Date      string `json:"date"`
		StartTime string `json:"start_time"`
		EndTime   string `json:"end_time"`
		Kind      string `json:"kind"`
	} `json:"overrides"`
	Busy []struct {
		Start time.Time `json:"start"`
		End   time.Time `json:"end"`
	} `json:"busy"`
	Now   time.Time `json:"now"`
	Range struct {
		First string `json:"first"`
		Last  string `json:"last"`
	} `json:"range"`
	TZ       string   `json:"tz"`
	Expected []string `json:"expected"`
}

// fixtures is every case of fixtures/slots/<name>.json, unchanged.
func fixtures(t *testing.T, name string) []fixture {
	t.Helper()

	//nolint:gosec // G304: a fixture name from this package's own tests.
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "fixtures", "slots", name+".json"))
	if err != nil {
		t.Fatal(err)
	}

	var file struct {
		Cases []fixture `json:"cases"`
	}

	err = json.Unmarshal(raw, &file)
	if err != nil {
		t.Fatal(err)
	}

	return file.Cases
}

func zone(t *testing.T, name string) *time.Location {
	t.Helper()

	location, err := time.LoadLocation(name)
	if err != nil {
		t.Fatal(err)
	}

	return location
}

func date(t *testing.T, iso string) time.Time {
	t.Helper()

	parsed, err := time.Parse(time.DateOnly, iso)
	if err != nil {
		t.Fatal(err)
	}

	return parsed
}

// query is the Query of a shared case.
func (f fixture) query(t *testing.T) Query {
	t.Helper()

	schedule := availability.Schedule{TimeZone: zone(t, f.TimeZone)}
	for _, w := range f.Weekly {
		schedule.Weekly = append(schedule.Weekly, availability.Weekly(w))
	}

	for _, o := range f.Overrides {
		schedule.Overrides = append(schedule.Overrides, availability.Override{
			Date: date(t, o.Date), StartTime: o.StartTime, EndTime: o.EndTime, Kind: availability.Kind(o.Kind),
		})
	}

	busy := make([]Interval, 0, len(f.Busy))
	for _, b := range f.Busy {
		busy = append(busy, Interval(b))
	}

	return Query{
		Offering: availability.Offering{
			ID: 1, Slug: "intro-30", Name: "Intro",
			DurationMin: f.EventType.DurationMin, BufferBeforeMin: f.EventType.BufferBeforeMin,
			BufferAfterMin: f.EventType.BufferAfterMin, MinNoticeMin: f.EventType.MinNoticeMin,
			HorizonDays: f.EventType.HorizonDays,
		},
		Schedule: schedule,
		Busy:     busy,
		Now:      f.Now,
		Range:    Range{First: date(t, f.Range.First), Last: date(t, f.Range.Last)},
		TZ:       zone(t, f.TZ),
	}
}

// iso is slot starts as the ISO 8601 UTC strings the cases expect.
func iso(starts []time.Time) []string {
	out := make([]string, 0, len(starts))
	for _, start := range starts {
		out = append(out, start.Format(time.RFC3339))
	}

	return out
}

// The shared cases (slots V1, V2, V3): basic.json for .:V3, dst.json for
// the Europe/Warsaw spring-forward and fall-back of .:V4.
func TestComputeSharedCases(t *testing.T) {
	t.Parallel()

	for _, file := range []string{"basic", "dst"} {
		cases := fixtures(t, file)
		if len(cases) == 0 {
			t.Fatalf("fixtures/slots/%s.json holds no case", file)
		}

		for _, c := range cases {
			t.Run(file+"/"+c.Name, func(t *testing.T) {
				t.Parallel()

				starts, err := Compute(c.query(t))
				if err != nil {
					t.Fatal(err)
				}

				if got := iso(starts); !slices.Equal(got, c.Expected) {
					t.Errorf("got %v, want %v", got, c.Expected)
				}
			})
		}
	}
}

// monday is a Query with one Monday 09:00-10:00 range in Warsaw.
func monday(t *testing.T) Query {
	t.Helper()

	first := date(t, "2026-01-05")

	return Query{
		Offering: availability.Offering{DurationMin: 30, HorizonDays: 60},
		Schedule: availability.Schedule{
			TimeZone: zone(t, warsaw),
			Weekly:   []availability.Weekly{{Weekday: time.Monday, StartTime: at0900, EndTime: at1000}},
		},
		Now:   time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC),
		Range: Range{First: first, Last: first},
		TZ:    zone(t, warsaw),
	}
}

func TestComputeAnswersAscendingUTCStarts(t *testing.T) {
	t.Parallel()

	starts, err := Compute(monday(t))
	if err != nil {
		t.Fatal(err)
	}

	want := []time.Time{time.Date(2026, 1, 5, 8, 0, 0, 0, time.UTC), time.Date(2026, 1, 5, 8, 30, 0, 0, time.UTC)}
	if !slices.Equal(starts, want) {
		t.Errorf("got %v, want %v", starts, want)
	}

	for _, start := range starts {
		if start.Location() != time.UTC {
			t.Errorf("%v is not UTC", start)
		}
	}
}

func TestComputeAcceptsBusyInAnyZone(t *testing.T) {
	t.Parallel()

	query := monday(t)
	from := time.Date(2026, 1, 5, 9, 0, 0, 0, query.TZ)
	query.Busy = []Interval{{Start: from, End: from.Add(30 * time.Minute)}}

	starts, err := Compute(query)
	if err != nil {
		t.Fatal(err)
	}

	if got := iso(starts); !slices.Equal(got, []string{"2026-01-05T08:30:00Z"}) {
		t.Errorf("got %v", got)
	}
}

func TestComputeAnswersNothingPastTheHorizon(t *testing.T) {
	t.Parallel()

	query := monday(t)
	query.Range = Range{First: query.Range.First.AddDate(0, 0, 70), Last: query.Range.First.AddDate(0, 0, 76)}

	starts, err := Compute(query)
	if err != nil {
		t.Fatal(err)
	}

	if starts == nil || len(starts) != 0 {
		t.Errorf("got %#v, want an empty slice", starts)
	}
}

func TestComputeRefusesAMissingZone(t *testing.T) {
	t.Parallel()

	owner := monday(t)
	owner.Schedule.TimeZone = nil

	booker := monday(t)
	booker.TZ = nil

	for _, query := range []Query{owner, booker} {
		_, err := Compute(query)
		if !errors.Is(err, ErrZone) {
			t.Errorf("got %v, want ErrZone", err)
		}
	}
}

func TestComputeRefusesATimeThatIsNotAClock(t *testing.T) {
	t.Parallel()

	query := monday(t)
	query.Schedule.Weekly[0].EndTime = "ten"

	_, err := Compute(query)
	if !errors.Is(err, ErrClock) {
		t.Errorf("got %v, want ErrClock", err)
	}
}
