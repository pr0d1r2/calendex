package web

import "context"

type csrfKey struct{}

// WithCSRFToken is ctx carrying the request's CSRF token, which Layout
// renders as <meta name="csrf-token">. The auth node, which owns the
// token (go/internal C1), sets it; the shell names no product node.
func WithCSRFToken(ctx context.Context, token string) context.Context {
	return context.WithValue(ctx, csrfKey{}, token)
}

// CSRFToken is the token WithCSRFToken put on ctx, "" when none.
func CSRFToken(ctx context.Context) string {
	token, _ := ctx.Value(csrfKey{}).(string)

	return token
}
