package availability

import (
	"calendex/internal/availability/queries"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// introFields is a whole event type as #event-type-form sends it.
func introFields(slug string) url.Values {
	return fields(eventTypeScope,
		nameField, introCall, "slug", slug, durationField, "30", "buffer_before_min", "0",
		"buffer_after_min", "0", "min_notice_min", "0", "horizon_days", "60",
		"questions_text", "Topic *\nCompany", "active", "0", "active", "1")
}

// stored is the one event type at slug.
func storedAt(t *testing.T, db queries.DBTX, slug string) queries.EventType {
	t.Helper()

	rows, err := queries.New(db).ListEventTypes(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	for _, row := range rows {
		if row.Slug == slug {
			return row
		}
	}

	t.Fatalf("no event type at %q in %v", slug, rows)

	return queries.EventType{}
}

func TestListShowsEveryEventTypeInactiveTooInOneQuery(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	a := newNode(t, db, lateNovember())
	eventType(t, db, "list-hidden", "Hidden", inactive)
	b := owner(t, a, db)

	var resp reply

	if n := spent(counter, func() { resp = b.get(eventTypesPath) }); n != 1 {
		t.Errorf("GET %s sent %d queries; want 1", eventTypesPath, n)
	}

	for _, want := range []string{`id="event-types"`, "Hidden", "Inactive", `id="logout-form"`, `id="admin-nav"`} {
		if resp.code != http.StatusOK || !strings.Contains(resp.body, want) {
			t.Errorf("GET %s = %d, lacks %s", eventTypesPath, resp.code, want)
		}
	}
}

func TestNewShowsTheFormWithTheDefaults(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	var resp reply

	if n := spent(counter, func() { resp = b.get(eventTypesPath + "/new") }); n != 0 {
		t.Errorf("GET new sent %d queries; want none", n)
	}

	for _, want := range []string{`id="event-type-form"`, `id="event_type_horizon_days" value="60"`, "checked"} {
		if resp.code != http.StatusOK || !strings.Contains(resp.body, want) {
			t.Errorf("GET new = %d, lacks %s", resp.code, want)
		}
	}
}

func TestCreateStoresWhatTheFormSentAndGoesBackWith303(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	var resp reply

	if n := spent(counter, func() { resp = b.post(eventTypesPath, introFields("create-intro")) }); n != 1 {
		t.Errorf("POST create sent %d queries; want 1", n)
	}

	if resp.code != http.StatusSeeOther || resp.loc != eventTypesPath {
		t.Fatalf("POST create = %d → %q; want 303 %s", resp.code, resp.loc, eventTypesPath)
	}

	row := storedAt(t, db, "create-intro")
	if questionsText(decodeQuestions(row.Questions)) != "Topic *\nCompany" || !row.Active || row.DurationMin != 30 {
		t.Fatalf("stored %+v; want the form's fields", row)
	}

	if page := b.get(resp.loc); !strings.Contains(page.body, `<p id="notice">Event type saved.</p>`) {
		t.Fatalf("the list after create lacks the notice: %s", page.body)
	}
}

func TestCreateTakesTheTableDefaultsForFieldsNotSent(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)
	b.post(eventTypesPath, fields(eventTypeScope, nameField, "Short", "slug", "create-short", durationField, "15"))

	row := storedAt(t, db, "create-short")
	if row.BufferBeforeMin != 0 || row.BufferAfterMin != 0 || row.MinNoticeMin != 0 || row.HorizonDays != 60 ||
		!row.Active || string(row.Questions) != "[]" {
		t.Fatalf("stored %+v; want no buffers, no notice, 60 days, active, no questions", row)
	}
}

// availability:V1: slug [a-z0-9-]+, duration 5..480.
func TestCreateRefusesAnInvalidOneWith422AndTheFormAgain(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)
	form := introFields("Intro 30")
	form.Set("event_type[duration_min]", "4")

	resp := b.post(eventTypesPath, form)
	for _, want := range []string{
		errorsID, `id="event-type-form"`, slugInvalid, "Duration (minutes) must be in 5..480",
		`value="Intro 30"`,
	} {
		if resp.code != http.StatusUnprocessableEntity || !strings.Contains(resp.body, want) {
			t.Errorf("POST invalid = %d, lacks %s", resp.code, want)
		}
	}
}

// availability:V1: slug unique.
func TestCreateRefusesASlugAlreadyTaken(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	eventType(t, db, "taken-slug", "First")
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(eventTypesPath, introFields("taken-slug"))
	rows, _ := queries.New(db).ListEventTypes(t.Context())

	if resp.code != http.StatusUnprocessableEntity || !strings.Contains(resp.body, "Slug has already been taken") ||
		len(rows) != 1 {
		t.Fatalf("POST taken slug = %d, %d rows; want 422, has already been taken, 1 row", resp.code, len(rows))
	}
}

func TestCreateAnswers400WithoutTheEventTypeFields(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	b := owner(t, newNode(t, db, lateNovember()), db)

	if resp := b.post(eventTypesPath, url.Values{nameField: {"x"}}); resp.code != http.StatusBadRequest {
		t.Fatalf("POST without event_type = %d; want 400", resp.code)
	}
}

func TestEditShowsTheFormFilledIn(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "edit-intro", introCall, func(row *queries.CreateEventTypeParams) {
		row.Questions = encodeQuestions(parseQuestions("Topic *"))
	})
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.get(rowPath(eventTypesPath, id) + "/edit")
	for _, want := range []string{
		`value="edit-intro"`, "<h1>Edit Intro call</h1>", `name="_method" value="patch"`, ">Topic *</textarea>",
		`action="` + rowPath(eventTypesPath, id) + `"`,
	} {
		if resp.code != http.StatusOK || !strings.Contains(resp.body, want) {
			t.Errorf("GET edit = %d, lacks %s", resp.code, want)
		}
	}
}

func TestUpdateChangesTheFieldsSentAndGoesBackWith303(t *testing.T) {
	t.Parallel()

	db, counter := txDB(t)
	id := eventType(t, db, "update-intro", introCall)
	b := owner(t, newNode(t, db, lateNovember()), db)

	var resp reply

	if n := spent(counter, func() {
		resp = b.post(rowPath(eventTypesPath, id),
			withMethod(fields(eventTypeScope, durationField, "45", "active", "0"), "patch"))
	}); n != 2 {
		t.Errorf("PATCH sent %d queries; want 2", n)
	}

	row := storedAt(t, db, "update-intro")
	if resp.code != http.StatusSeeOther || row.DurationMin != 45 || row.Active || row.Name != introCall {
		t.Fatalf("PATCH = %d, stored %+v; want 303, 45 min, inactive, name kept", resp.code, row)
	}
}

func TestUpdateRefusesAnInvalidOneKeepingTheStoredOne(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "update-bad", introCall)
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(rowPath(eventTypesPath, id),
		withMethod(fields(eventTypeScope, durationField, "481", nameField, "Renamed"), "patch"))
	row := storedAt(t, db, "update-bad")

	if resp.code != http.StatusUnprocessableEntity || row.DurationMin != 30 ||
		!strings.Contains(resp.body, "<h1>Edit Intro call</h1>") || !strings.Contains(resp.body, `value="Renamed"`) {
		t.Fatalf("PATCH invalid = %d, stored %d min; want 422, the stored name in the heading, 30 min kept",
			resp.code, row.DurationMin)
	}
}

func TestUpdateRefusesASlugAnotherOneHolds(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	eventType(t, db, "update-held", "Held")
	id := eventType(t, db, "update-mine", "Mine")
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(rowPath(eventTypesPath, id), withMethod(fields(eventTypeScope, "slug", "update-held"), "patch"))
	if resp.code != http.StatusUnprocessableEntity || !strings.Contains(resp.body, "Slug has already been taken") {
		t.Fatalf("PATCH to a held slug = %d; want 422, has already been taken", resp.code)
	}

	resp = b.post(rowPath(eventTypesPath, id), withMethod(fields(eventTypeScope, "slug", "update-mine"), "put"))
	if resp.code != http.StatusSeeOther {
		t.Fatalf("PUT keeping its own slug = %d; want 303", resp.code)
	}
}

func TestUpdateAnswers400WithoutTheEventTypeFields(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "update-empty", introCall)
	b := owner(t, newNode(t, db, lateNovember()), db)

	if resp := b.post(rowPath(eventTypesPath, id), withMethod(url.Values{}, "patch")); resp.code != http.StatusBadRequest {
		t.Fatalf("PATCH without event_type = %d; want 400", resp.code)
	}
}

func TestDeleteRemovesOneAndGoesBackWith303(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "delete-intro", introCall)
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.post(rowPath(eventTypesPath, id), withMethod(url.Values{}, deleteMethod))
	rows, _ := queries.New(db).ListEventTypes(t.Context())

	if resp.code != http.StatusSeeOther || resp.loc != eventTypesPath || len(rows) != 0 {
		t.Fatalf("DELETE = %d → %q, %d left; want 303 %s, none", resp.code, resp.loc, len(rows), eventTypesPath)
	}

	if page := b.get(resp.loc); !strings.Contains(page.body, "Event type deleted.") {
		t.Fatalf("the list after delete lacks the notice: %s", page.body)
	}
}

// A save the database fails is 500, never a half-stored row.
func TestSavesAnswer500WhenTheDatabaseFails(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "broken-save", introCall)

	for _, c := range []struct {
		name   string
		failAt int64
		path   string
		form   url.Values
	}{
		{"create", 1, eventTypesPath, introFields("broken-new")},
		{"update", 2, rowPath(eventTypesPath, id), withMethod(fields(eventTypeScope, nameField, "x"), "patch")},
		{deleteMethod, 1, rowPath(eventTypesPath, id), withMethod(url.Values{}, deleteMethod)},
	} {
		b := owner(t, newNode(t, &flakyDB{db: db, failAt: c.failAt}, lateNovember()), db)
		if resp := b.post(c.path, c.form); resp.code != http.StatusInternalServerError {
			t.Errorf("%s with the database down = %d; want 500", c.name, resp.code)
		}
	}
}

func TestValidateRefusesEachFieldInTheRailsOrder(t *testing.T) {
	t.Parallel()

	form := eventTypeForm{
		Slug: "", Name: " ", DurationMin: "", BufferBeforeMin: "-1", BufferAfterMin: "1.5",
		MinNoticeMin: "x", HorizonDays: "0", QuestionsText: "?? *", Active: "",
	}

	_, errs := form.validate()
	want := refusals{
		"Slug can't be blank", slugInvalid, "Name can't be blank", "Duration (minutes) can't be blank",
		"Buffer before (minutes) must be greater than or equal to 0", "Buffer after (minutes) must be an integer",
		"Minimum notice (minutes) is not a number", "Horizon (days) must be greater than or equal to 1",
		"Active is not included in the list", "Questions is invalid",
	}

	if !slices.Equal(errs, want) {
		t.Fatalf("validate() = %q;\nwant %q", errs, want)
	}
}

// rails availability README: a slug may not be a path the app serves.
func TestValidateRefusesAReservedSlug(t *testing.T) {
	t.Parallel()

	for _, slug := range reservedSlugs {
		form := newEventTypeForm().merge(map[string]string{nameField: "x", slugField: slug, durationField: "30"})
		if _, errs := form.validate(); !slices.Equal(errs, refusals{"Slug is reserved"}) {
			t.Errorf("validate(slug %q) = %q; want is reserved", slug, errs)
		}
	}
}

// availability:V1: anything outside [a-z0-9-], a trailing newline too.
func TestValidateRefusesASlugOutsideTheFormat(t *testing.T) {
	t.Parallel()

	for _, slug := range []string{intro, "intro_30", "intro/30", "intró", "intro\n"} {
		form := newEventTypeForm().merge(map[string]string{nameField: "x", slugField: slug, durationField: "30"})
		if _, errs := form.validate(); !slices.Equal(errs, refusals{slugInvalid}) {
			t.Errorf("validate(slug %q) = %q; want is invalid", slug, errs)
		}
	}

	for _, slug := range []string{"intro-30", "a", "2026"} {
		form := newEventTypeForm().merge(map[string]string{nameField: "x", slugField: slug, durationField: "30"})
		if _, errs := form.validate(); len(errs) != 0 {
			t.Errorf("validate(slug %q) = %q; want valid", slug, errs)
		}
	}
}

// availability:V1, also as the database's checks.
func TestTheDatabaseRefusesWhatValidateRefuses(t *testing.T) {
	t.Parallel()

	for name, change := range map[string]func(*queries.CreateEventTypeParams){
		"slug":     func(row *queries.CreateEventTypeParams) { row.Slug = intro },
		"duration": func(row *queries.CreateEventTypeParams) { row.DurationMin = 481 },
		"buffer":   func(row *queries.CreateEventTypeParams) { row.BufferAfterMin = -1 },
		"horizon":  func(row *queries.CreateEventTypeParams) { row.HorizonDays = 0 },
	} {
		db, _ := txDB(t)
		row := queries.CreateEventTypeParams{Slug: "db-check", Name: "x", DurationMin: 30, HorizonDays: 1}
		row.Questions = []byte("[]")
		change(&row)

		_, err := queries.New(db).CreateEventType(t.Context(), row)
		if err == nil {
			t.Errorf("the database stored a bad %s", name)
		}
	}
}

func TestStoredFormReadsTheRowBack(t *testing.T) {
	t.Parallel()

	form := storedForm(queries.EventType{
		Name: intro, Slug: "intro", DurationMin: 30, BufferBeforeMin: 1, BufferAfterMin: 2,
		MinNoticeMin: 3, HorizonDays: 4, Questions: encodeQuestions([]Question{topic}), Active: false,
	})
	want := eventTypeForm{
		Name: intro, Slug: "intro", DurationMin: "30", BufferBeforeMin: "1", BufferAfterMin: "2",
		MinNoticeMin: "3", HorizonDays: "4", QuestionsText: "What to discuss? *", Active: "0",
	}

	if form != want || form.checked() {
		t.Fatalf("storedForm() = %+v; want %+v, unchecked", form, want)
	}
}

func TestSavedReadsARacedUniqueIndexAsTaken(t *testing.T) {
	t.Parallel()

	for _, err := range []error{pgx.ErrNoRows, &pgconn.PgError{Code: uniqueViolation}} {
		var errs refusals
		if rec := httptest.NewRecorder(); !saved(rec, err, &errs) ||
			!slices.Equal(errs, refusals{"Slug has already been taken"}) {
			t.Errorf("saved(%v) = %q; want has already been taken", err, errs)
		}
	}

	var errs refusals
	if rec := httptest.NewRecorder(); saved(rec, errBroken, &errs) || rec.Code != http.StatusInternalServerError {
		t.Fatalf("saved(broken) = %d; want 500 and done", rec.Code)
	}

	if rec := httptest.NewRecorder(); !saved(rec, nil, &errs) || len(errs) != 0 {
		t.Fatalf("saved(nil) = %q; want fine", errs)
	}
}

func TestEventTypeIDsAreListedOnTheirRows(t *testing.T) {
	t.Parallel()

	db, _ := txDB(t)
	id := eventType(t, db, "row-ids", "Rows")
	b := owner(t, newNode(t, db, lateNovember()), db)

	resp := b.get(eventTypesPath)
	if !strings.Contains(resp.body, `id="event-type-`+strconv.FormatInt(id, 10)+`"`) ||
		!strings.Contains(resp.body, `id="delete-event-type-`+strconv.FormatInt(id, 10)+`"`) {
		t.Fatalf("GET %s lacks the row and delete ids of %d", eventTypesPath, id)
	}
}
