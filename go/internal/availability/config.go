package availability

import (
	"cmp"
	"errors"
	"fmt"
	"time"
)

// DefaultTimeZone is the owner's zone when CALENDEX_TIME_ZONE is unset,
// the contract suite's (rails availability README).
const DefaultTimeZone = "Europe/Warsaw"

// errLocalZone refuses "Local": the machine's zone is not a named one.
var errLocalZone = errors.New(`"Local" is not a time zone name`)

// Config is the availability node's settings from root §I env, read once
// at boot.
type Config struct {
	// TimeZone is CALENDEX_TIME_ZONE, an IANA name: every weekly range and
	// override is wall-clock time in it (.:V4).
	TimeZone string
}

// ConfigFromEnv reads CALENDEX_TIME_ZONE through getenv.
func ConfigFromEnv(getenv func(string) string) Config {
	return Config{TimeZone: cmp.Or(getenv("CALENDEX_TIME_ZONE"), DefaultTimeZone)}
}

// location is the zone the config names; an unknown name is an error, so
// it stops the boot rather than every slot page (rails availability README).
func (c Config) location() (*time.Location, error) {
	if c.TimeZone == "Local" {
		return nil, fmt.Errorf("availability: time zone: %w", errLocalZone)
	}

	zone, err := time.LoadLocation(cmp.Or(c.TimeZone, DefaultTimeZone))
	if err != nil {
		return nil, fmt.Errorf("availability: time zone: %w", err)
	}

	return zone, nil
}
