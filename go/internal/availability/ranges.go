package availability

import (
	"calendex/internal/availability/queries"
	"calendex/internal/web"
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
func (a *Availability) listRules(req web.Request) web.Reply {
	return a.rulesPage(req, http.StatusOK, ruleForm{}, nil)
}

// createRule is POST /admin/availability: 303 back, or the page again
// with 422 and the reasons; 400 without rule fields.
func (a *Availability) createRule(req web.Request) web.Reply {
	sent, ok := scoped(req, ruleScope)
	if !ok {
		return web.Error(http.StatusBadRequest, "rule fields missing")
	}

	form := ruleForm{Weekday: sent["weekday"], StartTime: sent["start_time"], EndTime: sent["end_time"]}

	row, errs := form.validate()
	if len(errs) == 0 {
		_, err := queries.New(a.db).CreateRule(req.Context(), row)
		if !added(err, &errs) {
			return failed()
		}
	}

	if len(errs) > 0 {
		return a.rulesPage(req, http.StatusUnprocessableEntity, form, errs)
	}

	return back(req, rulesPath, rangeSaved)
}

// deleteRule is DELETE /admin/availability/:id: 303 back.
func (a *Availability) deleteRule(req web.Request) web.Reply {
	return remove(req, rulesPath, rangeDeleted, queries.New(a.db).DeleteRule)
}

func (a *Availability) rulesPage(req web.Request, status int, form ruleForm, errs refusals) web.Reply {
	rows, err := queries.New(a.db).ListRules(req.Context())
	if err != nil {
		return failed()
	}

	return render(status, RulesPage(a.zone.String(), rows, form, errs, notice(req)))
}

// listOverrides is GET /admin/overrides: the overrides and the form.
func (a *Availability) listOverrides(req web.Request) web.Reply {
	return a.overridesPage(req, http.StatusOK, overrideForm{}, nil)
}

// createOverride is POST /admin/overrides: 303 back, or the page again
// with 422 and the reasons; 400 without override fields.
func (a *Availability) createOverride(req web.Request) web.Reply {
	sent, ok := scoped(req, overrideScope)
	if !ok {
		return web.Error(http.StatusBadRequest, "override fields missing")
	}

	form := overrideForm{
		Date: sent["date"], StartTime: sent["start_time"], EndTime: sent["end_time"], Kind: sent["kind"],
	}

	row, errs := form.validate()
	if len(errs) == 0 {
		_, err := queries.New(a.db).CreateOverride(req.Context(), row)
		if !added(err, &errs) {
			return failed()
		}
	}

	if len(errs) > 0 {
		return a.overridesPage(req, http.StatusUnprocessableEntity, form, errs)
	}

	return back(req, overridesPath, rangeSaved)
}

// deleteOverride is DELETE /admin/overrides/:id: 303 back.
func (a *Availability) deleteOverride(req web.Request) web.Reply {
	return remove(req, overridesPath, rangeDeleted, queries.New(a.db).DeleteOverride)
}

func (a *Availability) overridesPage(req web.Request, status int, form overrideForm, errs refusals) web.Reply {
	rows, err := queries.New(a.db).ListOverrides(req.Context())
	if err != nil {
		return failed()
	}

	return render(status, OverridesPage(a.zone.String(), rows, form, errs, notice(req)))
}

// added reads an insert's err: no row is an overlap with a sibling
// range; any other error is false: the handler answers 500.
func added(err error, errs *refusals) bool {
	if errors.Is(err, pgx.ErrNoRows) {
		*errs = append(*errs, overlap)

		return true
	}

	return err == nil
}

// remove deletes the row at the route's {id} with del, then 303 to path
// with message; 404 when there is none (Rails find).
func remove(req web.Request, path, message string, del func(context.Context, int64) (int64, error)) web.Reply {
	id, ok := pathID(req)
	if !ok {
		return web.NotFound()
	}

	deleted, err := del(req.Context(), id)
	if err != nil {
		return failed()
	}

	if deleted == 0 {
		return web.NotFound()
	}

	return back(req, path, message)
}
