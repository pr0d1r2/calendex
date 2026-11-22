package availability

import (
	"calendex/internal/availability/queries"
	"regexp"
	"strings"
	"testing"
	"time"
)

// optionsOf is the option texts of the select named name, in order.
func optionsOf(page, name string) []string {
	start := strings.Index(page, `name="`+name+`"`)
	if start < 0 {
		return nil
	}

	end := strings.Index(page[start:], "</select>")
	texts := []string{}

	for _, match := range regexp.MustCompile(`<option[^>]*>\s*([^<]*?)\s*</option>`).
		FindAllStringSubmatch(page[start:start+end], -1) {
		texts = append(texts, match[1])
	}

	return texts
}

func TestRulesPageShowsEachRangeByDayAndWallClockHours(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, RulesPage(warsaw, []queries.ListRulesRow{
		{ID: 7, Weekday: 0, StartTime: at1000, EndTime: "14:30"},
	}, ruleForm{}, nil, ""))
	assertHas(t, page,
		"<h1>Weekly availability</h1>", `<p id="time-zone">Times are wall-clock in Europe/Warsaw.</p>`,
		`<table id="rules">`, `<tr id="rule-7"><td>Sunday</td><td>10:00-14:30</td>`,
		`<form class="button_to" method="post" action="/admin/availability/7" id="delete-rule-7">`,
		`<input type="hidden" name="_method" value="delete"`)
}

// root §I field names rule[weekday|start_time|end_time].
func TestRulesPagePostsTheFormToTheList(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, RulesPage(warsaw, nil, ruleForm{Weekday: "0", StartTime: "08:00"},
		[]string{"To " + afterStart}, "Saved."))
	assertHas(t, page,
		`<form id="rule-form" action="/admin/availability" accept-charset="UTF-8" method="post">`,
		`name="authenticity_token"`, `<select autocomplete="off" name="rule[weekday]" id="rule_weekday">`,
		`<option value="1">`, `<option value="0" selected>`,
		`<input type="time" name="rule[start_time]" id="rule_start_time" value="08:00" required autocomplete="off">`,
		`name="rule[end_time]"`, `<ul id="errors"><li>To must be after the start time</li></ul>`,
		`<p id="notice">Saved.</p>`)

	days := []string{"Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"}
	if got := optionsOf(page, "rule[weekday]"); strings.Join(got, ",") != strings.Join(days, ",") {
		t.Fatalf("rule[weekday] options = %v; want Monday first", got)
	}
}

func TestOverridesPageShowsEachOverrideByDateHoursAndKind(t *testing.T) {
	t.Parallel()

	page := renderHTML(t, OverridesPage(warsaw, []queries.ListOverridesRow{{
		ID: 5, Date: time.Date(2026, 12, 24, 0, 0, 0, 0, time.UTC), StartTime: "18:00", EndTime: "20:00", Kind: string(Add),
	}}, overrideForm{Kind: string(Remove), Date: "2026-12-31"}, nil, ""))
	assertHas(t, page,
		"<h1>Date overrides</h1>", `id="time-zone"`, `<table id="overrides">`,
		`<tr id="override-5"><td>December 24, 2026</td><td>18:00-20:00</td><td>Add hours</td>`,
		`action="/admin/overrides/5" id="delete-override-5"`,
		`<form id="override-form" action="/admin/overrides" accept-charset="UTF-8" method="post">`,
		`<input type="date" name="override[date]" id="override_date" value="2026-12-31" required autocomplete="off">`,
		`name="override[start_time]"`, `name="override[end_time]"`, `<option value="remove" selected>`)

	if got := optionsOf(page, "override[kind]"); strings.Join(got, ",") != "Add hours,Remove hours" {
		t.Fatalf("override[kind] options = %v; want both kinds", got)
	}
}

func TestOptionsOfFindsNothingForAMissingSelect(t *testing.T) {
	t.Parallel()

	if got := optionsOf("<p></p>", "x"); got != nil {
		t.Fatalf("optionsOf() = %v; want nil", got)
	}
}
