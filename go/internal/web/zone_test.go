package web_test

import (
	"calendex/internal/web"
	"testing"
)

// A zone is read from the tz database once per process, not per request:
// every later load of the name is the same *time.Location.
func TestLoadLocationReadsEachZoneOnce(t *testing.T) {
	t.Parallel()

	first, err := web.LoadLocation("Europe/Warsaw")
	if err != nil || first.String() != "Europe/Warsaw" {
		t.Fatalf("LoadLocation() = %v, %v; want Europe/Warsaw", first, err)
	}

	again, _ := web.LoadLocation("Europe/Warsaw")
	if again != first {
		t.Fatal("a second LoadLocation read the zone again; want the cached one")
	}
}

func TestLoadLocationRefusesAnUnknownZone(t *testing.T) {
	t.Parallel()

	_, err := web.LoadLocation("Mars/Olympus")
	if err == nil {
		t.Fatal("LoadLocation(Mars/Olympus) = nil error")
	}
}
