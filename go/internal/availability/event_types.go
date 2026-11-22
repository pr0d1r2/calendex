package availability

import (
	"calendex/internal/availability/queries"
	"errors"
	"net/http"
	"regexp"
	"slices"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// The flash notices of /admin/event_types (the Rails locale's words).
const (
	eventTypeSaved   = "Event type saved."
	eventTypeDeleted = "Event type deleted."
)

// eventTypeScope is the form's field scope: event_type[name] and so on.
const eventTypeScope = "event_type"

// uniqueViolation is PostgreSQL's SQLSTATE for a unique index refusal.
const uniqueViolation = "23505"

// The bounds of availability:V1 and the Rails table's checks.
const (
	minDuration = 5
	maxDuration = 480
)

// slugFormat is availability:V1's [a-z0-9-]+, the whole text.
var slugFormat = regexp.MustCompile(`^[a-z0-9-]+$`)

// reservedSlugs are first path segments the app already serves; a slug
// there would never be reached (rails availability README).
//
//nolint:gochecknoglobals // a fixed list, read only.
var reservedSlugs = []string{"admin", "assets", "b", "login", "logout", "oauth", "rails", "up"}

// eventTypeForm is #event-type-form's fields as text, as sent or as
// stored, so a refused save shows the owner what they typed.
type eventTypeForm struct {
	Name            string
	Slug            string
	DurationMin     string
	BufferBeforeMin string
	BufferAfterMin  string
	MinNoticeMin    string
	HorizonDays     string
	QuestionsText   string
	Active          string
}

// newEventTypeForm holds the table's defaults: no buffers, no notice,
// 60 days, no questions, active.
func newEventTypeForm() eventTypeForm {
	return eventTypeForm{BufferBeforeMin: "0", BufferAfterMin: "0", MinNoticeMin: "0", HorizonDays: "60", Active: "1"}
}

// storedForm is the form for a stored event type.
func storedForm(row queries.EventType) eventTypeForm {
	active := "0"
	if row.Active {
		active = "1"
	}

	return eventTypeForm{
		Name:            row.Name,
		Slug:            row.Slug,
		DurationMin:     strconv.Itoa(int(row.DurationMin)),
		BufferBeforeMin: strconv.Itoa(int(row.BufferBeforeMin)),
		BufferAfterMin:  strconv.Itoa(int(row.BufferAfterMin)),
		MinNoticeMin:    strconv.Itoa(int(row.MinNoticeMin)),
		HorizonDays:     strconv.Itoa(int(row.HorizonDays)),
		QuestionsText:   questionsText(decodeQuestions(row.Questions)),
		Active:          active,
	}
}

// merge is f with every field the request sent; the others keep their
// value, as Rails assign_attributes.
func (f eventTypeForm) merge(sent map[string]string) eventTypeForm {
	for name, field := range map[string]*string{
		"name": &f.Name, "slug": &f.Slug, "duration_min": &f.DurationMin,
		"buffer_before_min": &f.BufferBeforeMin, "buffer_after_min": &f.BufferAfterMin,
		"min_notice_min": &f.MinNoticeMin, "horizon_days": &f.HorizonDays,
		"questions_text": &f.QuestionsText, "active": &f.Active,
	} {
		if value, ok := sent[name]; ok {
			*field = value
		}
	}

	return f
}

// checked is whether the active box shows ticked.
func (f eventTypeForm) checked() bool {
	return f.Active != "" && !slices.Contains(falseValues, f.Active)
}

// validate is the row f describes and why it is refused, in the Rails
// model's order (availability:V1); the slug's uniqueness is the index's.
func (f eventTypeForm) validate() (queries.CreateEventTypeParams, refusals) {
	var errs refusals

	errs.present("Slug", f.Slug)

	if !slugFormat.MatchString(f.Slug) {
		errs.add("Slug", "is invalid")
	}

	if slices.Contains(reservedSlugs, f.Slug) {
		errs.add("Slug", "is reserved")
	}

	errs.present("Name", f.Name)

	row := queries.CreateEventTypeParams{
		Slug:            f.Slug,
		Name:            f.Name,
		DurationMin:     errs.integer("Duration (minutes)", f.DurationMin, minDuration, maxDuration),
		BufferBeforeMin: errs.integer("Buffer before (minutes)", f.BufferBeforeMin, 0, unbounded),
		BufferAfterMin:  errs.integer("Buffer after (minutes)", f.BufferAfterMin, 0, unbounded),
		MinNoticeMin:    errs.integer("Minimum notice (minutes)", f.MinNoticeMin, 0, unbounded),
		HorizonDays:     errs.integer("Horizon (days)", f.HorizonDays, 1, unbounded),
		Active:          errs.boolean("Active", f.Active),
	}

	questions := parseQuestions(f.QuestionsText)
	if !questionsValid(questions) {
		errs.add("Questions", "is invalid")
	}

	row.Questions = encodeQuestions(questions)

	return row, errs
}

// listEventTypes is GET /admin/event_types: every one, inactive too.
func (a *Availability) listEventTypes(w http.ResponseWriter, r *http.Request) {
	rows, err := queries.New(a.db).ListEventTypes(r.Context())
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, EventTypesPage(rows, notice(r)))
}

// newEventType is GET /admin/event_types/new: the form with the defaults.
func (*Availability) newEventType(w http.ResponseWriter, r *http.Request) {
	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, http.StatusOK, NewEventTypePage(newEventTypeForm(), nil, notice(r)))
}

// createEventType is POST /admin/event_types: 303 to the list, or the
// form again with 422 and the reasons; 400 without event_type fields.
func (a *Availability) createEventType(w http.ResponseWriter, r *http.Request) {
	sent, ok := scoped(r, eventTypeScope)
	if !ok {
		http.Error(w, "event_type fields missing", http.StatusBadRequest)

		return
	}

	form := newEventTypeForm().merge(sent)

	row, errs := form.validate()
	if len(errs) == 0 {
		_, err := queries.New(a.db).CreateEventType(r.Context(), row)
		if !saved(w, err, &errs) {
			return
		}
	}

	if len(errs) > 0 {
		//nolint:contextcheck // a templ component takes its context at Render, inside render.
		render(w, r, http.StatusUnprocessableEntity, NewEventTypePage(form, errs, notice(r)))

		return
	}

	back(w, r, eventTypesPath, eventTypeSaved)
}

// editEventType is GET /admin/event_types/:id/edit: the stored fields.
func (a *Availability) editEventType(w http.ResponseWriter, r *http.Request) {
	row, ok := a.stored(w, r)
	if ok {
		//nolint:contextcheck // a templ component takes its context at Render, inside render.
		render(w, r, http.StatusOK, EditEventTypePage(row.ID, row.Name, storedForm(row), nil, notice(r)))
	}
}

// updateEventType is PATCH /admin/event_types/:id: the fields sent over
// the stored ones, 303 to the list, or the form again with 422, the
// stored event type unchanged.
func (a *Availability) updateEventType(w http.ResponseWriter, r *http.Request) {
	stored, ok := a.stored(w, r)
	if !ok {
		return
	}

	sent, ok := scoped(r, eventTypeScope)
	if !ok {
		http.Error(w, "event_type fields missing", http.StatusBadRequest)

		return
	}

	form := storedForm(stored).merge(sent)

	row, errs := form.validate()
	if len(errs) == 0 {
		updated, err := queries.New(a.db).UpdateEventType(r.Context(), queries.UpdateEventTypeParams{
			Slug: row.Slug, Name: row.Name, DurationMin: row.DurationMin,
			BufferBeforeMin: row.BufferBeforeMin, BufferAfterMin: row.BufferAfterMin,
			MinNoticeMin: row.MinNoticeMin, HorizonDays: row.HorizonDays,
			Questions: row.Questions, Active: row.Active, ID: stored.ID,
		})
		if err == nil && updated == 0 {
			err = pgx.ErrNoRows
		}

		if !saved(w, err, &errs) {
			return
		}
	}

	if len(errs) > 0 {
		//nolint:contextcheck // a templ component takes its context at Render, inside render.
		render(w, r, http.StatusUnprocessableEntity, EditEventTypePage(stored.ID, stored.Name, form, errs, notice(r)))

		return
	}

	back(w, r, eventTypesPath, eventTypeSaved)
}

// deleteEventType is DELETE /admin/event_types/:id: 303 to the list.
func (a *Availability) deleteEventType(w http.ResponseWriter, r *http.Request) {
	remove(w, r, eventTypesPath, eventTypeDeleted, queries.New(a.db).DeleteEventType)
}

// stored is the event type at the route's {id}; 404 (false) when there
// is none, 500 when the database fails.
func (a *Availability) stored(w http.ResponseWriter, r *http.Request) (queries.EventType, bool) {
	id, ok := pathID(r)
	if !ok {
		http.NotFound(w, r)

		return queries.EventType{}, false
	}

	row, err := queries.New(a.db).EventTypeByID(r.Context(), id)
	if errors.Is(err, pgx.ErrNoRows) {
		http.NotFound(w, r)

		return row, false
	}

	if err != nil {
		failed(w)

		return row, false
	}

	return row, true
}

// saved reads a save's err: no row, or the unique index's refusal when
// two saves race, is the slug's "has already been taken"
// (availability:V1); any other error answers 500 and is false: the
// handler is done.
func saved(w http.ResponseWriter, err error, errs *refusals) bool {
	var pgErr *pgconn.PgError
	if errors.Is(err, pgx.ErrNoRows) || (errors.As(err, &pgErr) && pgErr.Code == uniqueViolation) {
		errs.add("Slug", "has already been taken")

		return true
	}

	if err != nil {
		failed(w)

		return false
	}

	return true
}
