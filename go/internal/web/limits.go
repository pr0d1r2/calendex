package web

import (
	"net/http"
	"time"
)

// The bounds both web stacks put on a request (go V5): chi's
// http.Server and Fiber's config take the same numbers, Fiber's own
// defaults where it had them.
const (
	// ReadTimeout bounds reading a request, header and body.
	ReadTimeout = 5 * time.Second
	// WriteTimeout bounds answering one: the slowest page waits on Google
	// for at most 2 s per request, 3 requests with a refresh (root V5).
	WriteTimeout = 30 * time.Second
	// IdleTimeout bounds a keep-alive connection waiting for its next
	// request.
	IdleTimeout = 60 * time.Second
	// BodyLimit is the largest request body taken, Fiber's default 4 MiB;
	// no form comes near it.
	BodyLimit = 4 << 20
)

// limitBody refuses a body over BodyLimit with 413, as Fiber does, and
// cuts a chunked one at the limit (http.MaxBytesReader), before any
// middleware parses a form: net/http's ParseForm alone reads up to 10 MB.
func limitBody(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.ContentLength > BodyLimit {
			Write(w, r, Error(http.StatusRequestEntityTooLarge, http.StatusText(http.StatusRequestEntityTooLarge)))

			return
		}

		r.Body = http.MaxBytesReader(w, r.Body, BodyLimit)
		next.ServeHTTP(w, r)
	})
}
