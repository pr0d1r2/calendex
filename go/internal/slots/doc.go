// Package slots is the slots node (go/internal C1): pure slot computation.
// Compute turns an event type, the owner's schedule, busy intervals and
// now into the free slot starts (.:V3, .:V4): no DB, no HTTP, no clock.
// Its law is the SPEC.md beside this file and the readings of
// rails/packs/slots/README.md; README.md has the Go choices.
package slots
