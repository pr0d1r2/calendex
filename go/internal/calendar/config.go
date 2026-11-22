package calendar

import "cmp"

// The root §I env defaults (rails calendar README): the local fake Google
// (root C5, port 3110) serves the API and OAuth on one host; real Google
// splits them, hence two bases.
const (
	DefaultGoogleBase   = "http://localhost:3110"
	DefaultClientID     = "calendex-local"
	DefaultClientSecret = "calendex-local-secret" //nolint:gosec // the fake Google's public test secret.
	defaultPort         = "3103"                  // the go build's root §I port (go C6).
)

// Config is the calendar node's settings from root §I env, read once at
// boot.
type Config struct {
	// APIBase is GOOGLE_API_BASE; calls go to APIBase + /calendar/v3/...
	APIBase string
	// OAuthBase is GOOGLE_OAUTH_BASE: /o/oauth2/v2/auth, /token, /revoke.
	OAuthBase string
	// ClientID and ClientSecret are GOOGLE_CLIENT_ID and _SECRET.
	ClientID, ClientSecret string
	// RedirectURI is http://localhost:$PORT/oauth/callback: this local
	// server, never the request Host header (rails calendar README).
	RedirectURI string
	// SecretKey is CALENDEX_SECRET_KEY, from which the refresh token's
	// encryption key is derived (.:V10); empty means a random key for this
	// process.
	SecretKey string
}

// ConfigFromEnv reads the GOOGLE_* settings, PORT and CALENDEX_SECRET_KEY
// through getenv.
func ConfigFromEnv(getenv func(string) string) Config {
	return Config{
		APIBase:      cmp.Or(getenv("GOOGLE_API_BASE"), DefaultGoogleBase),
		OAuthBase:    cmp.Or(getenv("GOOGLE_OAUTH_BASE"), DefaultGoogleBase),
		ClientID:     cmp.Or(getenv("GOOGLE_CLIENT_ID"), DefaultClientID),
		ClientSecret: cmp.Or(getenv("GOOGLE_CLIENT_SECRET"), DefaultClientSecret),
		RedirectURI:  "http://localhost:" + cmp.Or(getenv("PORT"), defaultPort) + "/oauth/callback",
		SecretKey:    getenv("CALENDEX_SECRET_KEY"),
	}
}
