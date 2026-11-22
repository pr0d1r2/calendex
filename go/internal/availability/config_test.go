package availability

import (
	"strings"
	"testing"
)

const warsaw = "Europe/Warsaw"

func TestConfigFromEnvReadsTheZone(t *testing.T) {
	t.Parallel()

	got := ConfigFromEnv(func(key string) string {
		if key == "CALENDEX_TIME_ZONE" {
			return auckland
		}

		return ""
	})
	if got.TimeZone != auckland {
		t.Fatalf("ConfigFromEnv() = %+v; want Pacific/Auckland", got)
	}
}

func TestConfigFromEnvDefaultsToWarsaw(t *testing.T) {
	t.Parallel()

	if got := ConfigFromEnv(func(string) string { return "" }); got.TimeZone != warsaw {
		t.Fatalf("ConfigFromEnv() = %+v; want %s", got, warsaw)
	}
}

func TestLocationLoadsTheNamedZone(t *testing.T) {
	t.Parallel()

	zone, err := Config{TimeZone: warsaw}.location()
	if err != nil || zone.String() != warsaw {
		t.Fatalf("location() = %v, %v; want %s", zone, err, warsaw)
	}
}

func TestLocationOfAnEmptyConfigIsWarsaw(t *testing.T) {
	t.Parallel()

	zone, err := Config{}.location()
	if err != nil || zone.String() != warsaw {
		t.Fatalf("location() = %v, %v; want %s", zone, err, warsaw)
	}
}

func TestLocationRefusesAnUnknownZone(t *testing.T) {
	t.Parallel()

	for _, name := range []string{"Mars/Olympus", "Local"} {
		_, err := Config{TimeZone: name}.location()
		if err == nil || !strings.Contains(err.Error(), "availability: time zone") {
			t.Errorf("location(%q) = %v; want a time zone error", name, err)
		}
	}
}
