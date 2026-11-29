package web

import (
	"sync"
	"time"
)

// zones holds every zone loaded so far, by name. Only zones that load are
// kept, so the cache is bounded by the tz database, not by request input.
var zones sync.Map //nolint:gochecknoglobals // the process-wide zone cache.

// LoadLocation is time.LoadLocation, read from the tz database once per
// name and process: the slot page, the booking POST and every mail name a
// zone, and each read was a file open and parse.
func LoadLocation(name string) (*time.Location, error) {
	if zone, ok := zones.Load(name); ok {
		return zone.(*time.Location), nil //nolint:forcetypeassert // only *time.Location is stored.
	}

	zone, err := time.LoadLocation(name)
	if err != nil {
		return nil, err //nolint:wrapcheck // time's own error names the zone.
	}

	cached, _ := zones.LoadOrStore(name, zone)

	return cached.(*time.Location), nil //nolint:forcetypeassert // as above.
}
