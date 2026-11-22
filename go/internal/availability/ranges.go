package availability

import (
	"calendex/internal/availability/queries"
	"context"
	"errors"
	"net/http"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
)

// The flash notices of both range pages (the Rails locale's words).
const (
	rangeSaved   = "Saved."
	rangeDeleted = "Deleted."
)

// The form scopes: rule[weekday], override[date] and so on.
const (
	ruleScope     = "rule"
	overrideScope = "override"
)

// lastWeekday is Saturday, time.Weekday's and the table's 6.
const lastWeekday = int64(time.Saturday)

// ruleForm is #rule-form's fields as sent, kept for a refused save.
type ruleForm struct {
	Weekday   string
	StartTime string
	EndTime   string
}

// overrideForm is #override-form's fields as sent, kept likewise.
type overrideForm struct {
	Date      string
	StartTime string
	EndTime   string
	Kind      string
}

// validate is the weekly range f describes and why it is refused, the
// Rails model's order: the range (availability:V1), then the weekday.
// Overlap is the insert's to find.
func (f ruleForm) validate() (queries.CreateRuleParams, refusals) {
	var errs refusals

	start, end := errs.timeRange(f.StartTime, f.EndTime)
	weekday := errs.integer("Weekday", f.Weekday, 0, lastWeekday)

	return queries.CreateRuleParams{Weekday: weekday, StartTime: start, EndTime: end}, errs
}

// validate is the override f describes and why it is refused: the range,
// then the date, then the kind, add or remove.
func (f overrideForm) validate() (queries.CreateOverrideParams, refusals) {
	var errs refusals

	start, end := errs.timeRange(f.StartTime, f.EndTime)
	date := errs.date("Date", f.Date)

	switch {
	case f.Kind == "":
		errs.add("Kind", blank)
	case !slices.Contains([]Kind{Add, Remove}, Kind(f.Kind)):
		errs.add("Kind", notIncluded)
	}

	return queries.CreateOverrideParams{Date: date, StartTime: start, EndTime: end, Kind: f.Kind}, errs
}

// listRules is GET /admin/availability: the weekly ranges and the form.
func (a *Availability) listRules(w http.ResponseWriter, r *http.Request) {
	a.rulesPage(w, r, http.StatusOK, ruleForm{}, nil)
}

// createRule is POST /admin/availability: 303 back, or the page again
// with 422 and the reasons; 400 without rule fields.
func (a *Availability) createRule(w http.ResponseWriter, r *http.Request) {
	sent, ok := scoped(r, ruleScope)
	if !ok {
		http.Error(w, "rule fields missing", http.StatusBadRequest)

		return
	}

	form := ruleForm{Weekday: sent["weekday"], StartTime: sent["start_time"], EndTime: sent["end_time"]}

	row, errs := form.validate()
	if len(errs) == 0 {
		_, err := queries.New(a.db).CreateRule(r.Context(), row)
		if !added(w, err, &errs) {
			return
		}
	}

	if len(errs) > 0 {
		a.rulesPage(w, r, http.StatusUnprocessableEntity, form, errs)

		return
	}

	back(w, r, rulesPath, rangeSaved)
}

// deleteRule is DELETE /admin/availability/:id: 303 back.
func (a *Availability) deleteRule(w http.ResponseWriter, r *http.Request) {
	remove(w, r, rulesPath, rangeDeleted, queries.New(a.db).DeleteRule)
}

func (a *Availability) rulesPage(w http.ResponseWriter, r *http.Request, status int, form ruleForm, errs refusals) {
	rows, err := queries.New(a.db).ListRules(r.Context())
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, status, RulesPage(a.zone.String(), rows, form, errs, notice(r)))
}

// listOverrides is GET /admin/overrides: the overrides and the form.
func (a *Availability) listOverrides(w http.ResponseWriter, r *http.Request) {
	a.overridesPage(w, r, http.StatusOK, overrideForm{}, nil)
}

// createOverride is POST /admin/overrides: 303 back, or the page again
// with 422 and the reasons; 400 without override fields.
func (a *Availability) createOverride(w http.ResponseWriter, r *http.Request) {
	sent, ok := scoped(r, overrideScope)
	if !ok {
		http.Error(w, "override fields missing", http.StatusBadRequest)

		return
	}

	form := overrideForm{
		Date: sent["date"], StartTime: sent["start_time"], EndTime: sent["end_time"], Kind: sent["kind"],
	}

	row, errs := form.validate()
	if len(errs) == 0 {
		_, err := queries.New(a.db).CreateOverride(r.Context(), row)
		if !added(w, err, &errs) {
			return
		}
	}

	if len(errs) > 0 {
		a.overridesPage(w, r, http.StatusUnprocessableEntity, form, errs)

		return
	}

	back(w, r, overridesPath, rangeSaved)
}

// deleteOverride is DELETE /admin/overrides/:id: 303 back.
func (a *Availability) deleteOverride(w http.ResponseWriter, r *http.Request) {
	remove(w, r, overridesPath, rangeDeleted, queries.New(a.db).DeleteOverride)
}

func (a *Availability) overridesPage(
	w http.ResponseWriter, r *http.Request, status int, form overrideForm, errs refusals,
) {
	rows, err := queries.New(a.db).ListOverrides(r.Context())
	if err != nil {
		failed(w)

		return
	}

	//nolint:contextcheck // a templ component takes its context at Render, inside render.
	render(w, r, status, OverridesPage(a.zone.String(), rows, form, errs, notice(r)))
}

// added reads an insert's err: no row is an overlap with a sibling
// range; any other error answers 500 and is false: the handler is done.
func added(w http.ResponseWriter, err error, errs *refusals) bool {
	if errors.Is(err, pgx.ErrNoRows) {
		*errs = append(*errs, overlap)

		return true
	}

	if err != nil {
		failed(w)

		return false
	}

	return true
}

// remove deletes the row at the route's {id} with del, then 303 to path
// with message; 404 when there is none (Rails find).
func remove(
	w http.ResponseWriter, r *http.Request, path, message string, del func(context.Context, int64) (int64, error),
) {
	id, ok := pathID(r)
	if !ok {
		http.NotFound(w, r)

		return
	}

	deleted, err := del(r.Context(), id)
	if err != nil {
		failed(w)

		return
	}

	if deleted == 0 {
		http.NotFound(w, r)

		return
	}

	back(w, r, path, message)
}
