package availability

import (
	"calendex/internal/availability/queries"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"testing"
	"time"
)

// raw is a stored column as PostgreSQL holds it, untouched by any Go zone.
func raw(t *testing.T, db queries.DBTX, sql string) string {
	t.Helper()

	var value string

	err := db.QueryRow(t.Context(), sql).Scan(&value)
	if err != nil {
		t.Fatal(err)
	}

	return value
}

func TestRulesPageShowsTheRangesTheZoneAndTheFormInOneQuery(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	rule(t, db, 0, at1000, "14:30")
	b := owner(t, newNode(t, db, lateNovember()), db)

	var resp reply

	if n := spent(counter, func() { resp = b.get(rulesPath) }); n != 1 {
		t.Errorf("GET %s sent %d queries; want 1", rulesPath, n)
	}

	for _, want := range []string{
		`id="rules"`, "<td>Sunday</td><td>10:00-14:30</td>", `id="rule-form"`,
		`<p id="time-zone">Times are wall-clock in Europe/Warsaw.</p>`, `id="logout-form"`,
	} {
		if resp.code != http.StatusOK || !strings.Contains(resp.body, want) {
			t.Errorf("GET %s = %d, lacks %s", rulesPath, resp.code, want)
		}
	}
}

func TestAddingARuleGoesBackWith303AndSaysSo(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	var resp reply

	if n := spent(counter, func() {
		resp = b.post(rulesPath, fields(ruleScope, "weekday", "1", "start_time", at0900, "end_time", "17:00"))
	}); n != 1 {
		t.Errorf("POST %s sent %d queries; want 1", rulesPath, n)
	}

	if resp.code != http.StatusSeeOther || resp.loc != rulesPath {
		t.Fatalf("POST %s = %d → %q; want 303 back", rulesPath, resp.code, resp.loc)
	}

	page := b.get(rulesPath)
	if !strings.Contains(page.body, `<p id="notice">Saved.</p>`) ||
		!strings.Contains(page.body, "<td>Monday</td><td>09:00-17:00</td>") {
		t.Fatalf("the page after adding lacks the notice or the rule: %s", page.body)
	}
}

// availability:V1: start < end; the reasons and the page again with 422.
func TestARefusedRuleRendersThePageAgainWith422(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(rulesPath, fields(ruleScope, "weekday", "3", "start_time", "17:00", "end_time", at0900))
	for _, want := range []string{
		errorsID, "To " + afterStart, `id="rules"`, `<option value="3" selected>`,
		`value="17:00"`,
	} {
		if resp.code != http.StatusUnprocessableEntity || !strings.Contains(resp.body, want) {
			t.Errorf("POST bad rule = %d, lacks %s", resp.code, want)
		}
	}
}

// rails availability README: two weekly ranges on one weekday may not
// overlap; touching ends are fine, and so is another weekday.
func TestARuleMayNotOverlapAnotherOnItsWeekday(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	rule(t, db, 1, at0900, at1200)
	b := owner(t, newNode(t, db, lateNovember()), db)

	for _, c := range []struct {
		weekday, start, end string
		want                int
	}{
		{"1", at1100, at1300, http.StatusUnprocessableEntity},
		{"1", at1000, at1100, http.StatusUnprocessableEntity},
		{"1", at1200, at1300, http.StatusSeeOther},
		{"2", at0900, at1200, http.StatusSeeOther},
	} {
		resp := b.post(rulesPath, fields(ruleScope, "weekday", c.weekday, "start_time", c.start, "end_time", c.end))
		if resp.code != c.want || (c.want == http.StatusUnprocessableEntity &&
			!strings.Contains(resp.body, "<li>overlaps another range</li>")) {
			t.Errorf("POST %s %s-%s = %d; want %d", c.weekday, c.start, c.end, resp.code, c.want)
		}
	}
}

func TestAddingARuleAnswers400WithoutTheRuleFields(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	if resp := b.post(rulesPath, url.Values{"weekday": {"1"}}); resp.code != http.StatusBadRequest {
		t.Fatalf("POST without rule fields = %d; want 400", resp.code)
	}
}

func TestDeletingARuleGoesBackWith303(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := rule(t, db, 1, at0900, "17:00")
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(rowPath(rulesPath, id), withMethod(url.Values{}, deleteMethod))
	rows, _ := queries.New(db).ListRules(t.Context())

	if resp.code != http.StatusSeeOther || resp.loc != rulesPath || len(rows) != 0 {
		t.Fatalf("DELETE rule = %d → %q, %d left; want 303 back, none", resp.code, resp.loc, len(rows))
	}

	if page := b.get(rulesPath); !strings.Contains(page.body, `<p id="notice">Deleted.</p>`) {
		t.Fatalf("the page after delete lacks the notice: %s", page.body)
	}
}

// availability:V2, .:V4: stored as typed, whatever zone Go runs in; on
// the spring-forward night (Europe/Warsaw, 2026-03-29) too.
func TestARuleIsStoredWallClockAsTyped(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	a := newNode(t, db, time.Date(2026, 3, 29, 0, 0, 0, 0, time.UTC))
	a.zone, _ = time.LoadLocation(auckland)
	b := owner(t, a, db)
	b.post(rulesPath, fields(ruleScope, "weekday", "0", "start_time", "02:00", "end_time", "03:00"))

	stored := raw(t, db, "SELECT start_time::text || ' ' || end_time::text FROM availability_rules")
	weekly, _ := a.Rules(t.Context(), Offering{})

	if stored != "02:00:00 03:00:00" || len(weekly.Weekly) != 1 || weekly.Weekly[0].StartTime != "02:00" {
		t.Fatalf("stored %q, handed out %+v; want 02:00:00 03:00:00 and 02:00", stored, weekly.Weekly)
	}
}

func TestOverridesPageShowsDateHoursAndKind(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	dateOverride(t, db, christmasEve, Add)
	b := owner(t, newNode(t, db, lateNovember()), db)

	var resp reply

	if n := spent(counter, func() { resp = b.get(overridesPath) }); n != 1 {
		t.Errorf("GET %s sent %d queries; want 1", overridesPath, n)
	}

	for _, want := range []string{
		`id="overrides"`, "<td>December 24, 2026</td><td>10:00-11:00</td><td>Add hours</td>",
		`id="override-form"`, `id="time-zone"`,
	} {
		if resp.code != http.StatusOK || !strings.Contains(resp.body, want) {
			t.Errorf("GET %s = %d, lacks %s", overridesPath, resp.code, want)
		}
	}
}

// availability:V2: the override is stored as typed, wall-clock, on the
// fall-back night (Europe/Warsaw, 2026-10-25) too.
func TestAddingAnOverrideStoresItAsTyped(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	a := newNode(t, db, time.Date(2026, 10, 24, 12, 0, 0, 0, time.UTC))
	b := owner(t, a, db)

	resp := b.post(overridesPath,
		fields(overrideScope, "date", "2026-10-25", "start_time", "02:30", "end_time", "03:30", "kind", string(Remove)))
	if resp.code != http.StatusSeeOther || resp.loc != overridesPath {
		t.Fatalf("POST %s = %d → %q; want 303 back", overridesPath, resp.code, resp.loc)
	}

	schedule, _ := a.Rules(t.Context(), Offering{HorizonDays: 7})
	want := []Override{{
		Date: time.Date(2026, 10, 25, 0, 0, 0, 0, time.UTC), StartTime: "02:30", EndTime: "03:30", Kind: Remove,
	}}

	stored := raw(t, db, "SELECT date::text || ' ' || start_time::text || ' ' || kind FROM date_overrides")
	if !slices.Equal(schedule.Overrides, want) || stored != "2026-10-25 02:30:00 remove" {
		t.Fatalf("stored %q, handed out %+v; want %+v", stored, schedule.Overrides, want)
	}
}

func TestARefusedOverrideRendersThePageAgainWith422(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(overridesPath,
		fields(overrideScope, "date", christmasEve, "start_time", at1200, "end_time", "17:00", "kind", "block"))
	for _, want := range []string{errorsID, "Kind is not included in the list", `id="overrides"`} {
		if resp.code != http.StatusUnprocessableEntity || !strings.Contains(resp.body, want) {
			t.Errorf("POST bad override = %d, lacks %s", resp.code, want)
		}
	}
}

// rails availability README: two overrides of one kind on one date may
// not overlap; an add and a remove may (remove wins, .:V3).
func TestAnOverrideMayNotOverlapAnotherOfItsKindOnItsDate(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	dateOverride(t, db, christmasEve, Remove)
	b := owner(t, newNode(t, db, lateNovember()), db)

	for _, c := range []struct {
		date, kind string
		want       int
	}{
		{christmasEve, string(Remove), http.StatusUnprocessableEntity},
		{christmasEve, string(Add), http.StatusSeeOther},
		{"2026-12-25", string(Remove), http.StatusSeeOther},
	} {
		resp := b.post(overridesPath,
			fields(overrideScope, "date", c.date, "start_time", "10:30", "end_time", at1200, "kind", c.kind))
		if resp.code != c.want {
			t.Errorf("POST %s %s = %d; want %d", c.date, c.kind, resp.code, c.want)
		}
	}
}

func TestAddingAnOverrideAnswers400WithoutTheOverrideFields(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	if resp := b.post(overridesPath, url.Values{"date": {christmasEve}}); resp.code != http.StatusBadRequest {
		t.Fatalf("POST without override fields = %d; want 400", resp.code)
	}
}

func TestDeletingAnOverrideGoesBackWith303(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := dateOverride(t, db, christmasEve, Remove)
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(rowPath(overridesPath, id), withMethod(url.Values{}, deleteMethod))
	rows, _ := queries.New(db).ListOverrides(t.Context())

	if resp.code != http.StatusSeeOther || resp.loc != overridesPath || len(rows) != 0 {
		t.Fatalf("DELETE override = %d → %q, %d left; want 303 back, none", resp.code, resp.loc, len(rows))
	}
}

func TestRangeSavesAnswer500WhenTheDatabaseFails(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := rule(t, db, 1, at0900, "17:00")

	for _, c := range []struct {
		name string
		path string
		form url.Values
	}{
		{"add rule", rulesPath, fields(ruleScope, "weekday", "1", "start_time", "18:00", "end_time", "19:00")},
		{"add override", overridesPath, fields(overrideScope,
			"date", christmasEve, "start_time", at0900, "end_time", "17:00", "kind", string(Add))},
		{"delete rule", rowPath(rulesPath, id), withMethod(url.Values{}, deleteMethod)},
	} {
		b := owner(t, newNode(t, &flakyDB{db: db, failAt: 1}, lateNovember()), db)
		if resp := b.post(c.path, c.form); resp.code != http.StatusInternalServerError {
			t.Errorf("%s with the database down = %d; want 500", c.name, resp.code)
		}
	}
}

func TestRuleValidateRefusesEachFieldInTheRailsOrder(t *testing.T) {
	t.Parallel()

	for _, c := range []struct {
		form ruleForm
		want refusals
	}{
		{ruleForm{}, refusals{"From " + blank, "To can't be blank", "Weekday can't be blank"}},
		{
			ruleForm{Weekday: "7", StartTime: "25:00", EndTime: at0900},
			refusals{"From " + blank, "Weekday must be in 0..6"},
		},
		{
			ruleForm{Weekday: "x", StartTime: at0900, EndTime: at0900},
			refusals{"To " + afterStart, "Weekday is not a number"},
		},
		{ruleForm{Weekday: "6", StartTime: "9:00", EndTime: "23:59:30"}, nil},
	} {
		if _, errs := c.form.validate(); !slices.Equal(errs, c.want) {
			t.Errorf("validate(%+v) = %q; want %q", c.form, errs, c.want)
		}
	}
}

func TestOverrideValidateRefusesEachFieldInTheRailsOrder(t *testing.T) {
	t.Parallel()

	for _, c := range []struct {
		form overrideForm
		want refusals
	}{
		{overrideForm{}, refusals{"From " + blank, "To can't be blank", "Date can't be blank", "Kind can't be blank"}},
		{
			overrideForm{Date: "2026-02-30", StartTime: at0900, EndTime: at1000, Kind: string(Add)},
			refusals{"Date can't be blank"},
		},
		{overrideForm{Date: christmasEve, StartTime: at0900, EndTime: at1000, Kind: string(Remove)}, nil},
	} {
		if _, errs := c.form.validate(); !slices.Equal(errs, c.want) {
			t.Errorf("validate(%+v) = %q; want %q", c.form, errs, c.want)
		}
	}
}

// availability:V1, also as the database's checks.
func TestTheDatabaseRefusesABackwardsRangeAndAnotherKind(t *testing.T) {
	t.Parallel()

	for name, sql := range map[string]string{
		"backwards rule": `INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
			VALUES (1, '17:00', '09:00', now(), now())`,
		"weekday 7": `INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
			VALUES (7, '09:00', '17:00', now(), now())`,
		"block kind": `INSERT INTO date_overrides (date, start_time, end_time, kind, created_at, updated_at)
			VALUES ('2026-12-24', '09:00', '17:00', 'block', now(), now())`,
	} {
		db, _ := txDB(t)

		_, err := db.Exec(t.Context(), sql)
		if err == nil {
			t.Errorf("the database stored a %s", name)
		}
	}
}
