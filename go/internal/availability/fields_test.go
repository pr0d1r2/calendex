package availability

import (
	"calendex/internal/web"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
)

func TestIntegerReadsAWholeNumberInItsBounds(t *testing.T) {
	t.Parallel()

	var errs refusals
	if got := errs.integer("N", " 30 ", minDuration, maxDuration); got != 30 || len(errs) != 0 {
		t.Fatalf("integer(30) = %d, %q", got, errs)
	}
}

func TestIntegerRefusesWithTheRailsWords(t *testing.T) {
	t.Parallel()

	for raw, want := range map[string]string{
		"":                      "N can't be blank",
		"abc":                   "N is not a number",
		"4.5":                   "N must be an integer",
		"-1":                    "N must be greater than or equal to 0",
		"2147483648":            "N must be less than or equal to 2147483647",
		"99999999999999999999":  "N must be less than or equal to 2147483647",
		"-99999999999999999999": "N must be greater than or equal to 0",
	} {
		var errs refusals
		if got := errs.integer("N", raw, 0, unbounded); got != 0 || !slices.Equal(errs, refusals{want}) {
			t.Errorf("integer(%q) = %d, %q; want %q", raw, got, errs, want)
		}
	}

	var errs refusals
	if errs.integer("N", "481", minDuration, maxDuration); !slices.Equal(errs, refusals{"N must be in 5..480"}) {
		t.Fatalf("integer(481) refusals = %q", errs)
	}
}

// Rails' boolean type: its false texts, any other text true, blank nil.
func TestBooleanReadsAsRailsDoes(t *testing.T) {
	t.Parallel()

	for _, raw := range falseValues {
		var errs refusals
		if errs.boolean("A", raw) || len(errs) != 0 {
			t.Errorf("boolean(%q) is true or refused; want false", raw)
		}
	}

	var errs refusals
	if !errs.boolean("A", "1") || !errs.boolean("A", "yes") || len(errs) != 0 {
		t.Fatal("boolean(1), boolean(yes) is not true")
	}

	if errs.boolean("A", ""); !slices.Equal(errs, refusals{"A is not included in the list"}) {
		t.Fatalf("boolean(\"\") refusals = %q", errs)
	}
}

func TestClockReadsHoursAndMinutesWithOrWithoutSeconds(t *testing.T) {
	t.Parallel()

	var errs refusals

	start, end := errs.timeRange(at0900, "17:30:15")
	if start != "09:00:00" || end != "17:30:15" || len(errs) != 0 {
		t.Fatalf("timeRange() = %q, %q, %q", start, end, errs)
	}
}

func TestDateReadsAYearMonthDay(t *testing.T) {
	t.Parallel()

	var errs refusals
	if got := errs.date("D", christmasEve); got.Format("2006-01-02") != christmasEve || len(errs) != 0 {
		t.Fatalf("date() = %v, %q", got, errs)
	}
}

func TestScopedReadsTheLastValueOfEachScopedField(t *testing.T) {
	t.Parallel()

	body := "event_type%5Bactive%5D=0&event_type%5Bactive%5D=1&event_type%5Bname%5D=Intro&name=x&event_type%5Bodd=y"
	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", strings.NewReader(body))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	got, ok := scoped(web.NetRequest(req), eventTypeScope)
	if !ok || len(got) != 2 || got["active"] != "1" || got[nameField] != intro {
		t.Fatalf("scoped() = %v, %v; want active 1, name Intro", got, ok)
	}
}

func TestScopedIsFalseWithoutAScopedField(t *testing.T) {
	t.Parallel()

	req := httptest.NewRequestWithContext(t.Context(), http.MethodPost, "/", strings.NewReader("%zz"))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")

	if got, ok := scoped(web.NetRequest(req), ruleScope); ok || len(got) != 0 {
		t.Fatalf("scoped(broken body) = %v, %v; want none", got, ok)
	}
}
