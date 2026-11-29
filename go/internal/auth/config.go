package auth

import "cmp"

// defaultPort is the go build's root §I port (go C6).
const defaultPort = "3103"

// sessionKeyInfo binds the derived key to its one use, the session cookie.
const sessionKeyInfo = "calendex auth session cookie"

// Config is the auth node's settings from root §I env, read once at boot.
type Config struct {
	// BaseURL is the magic link's base, http://localhost:$PORT: this local
	// server, never the request Host header (rails auth README).
	BaseURL string
	// SecretKey is CALENDEX_SECRET_KEY, from which the session cookie's
	// signing key is derived; empty means a random key for this process.
	SecretKey string
	// Production is CALENDEX_ENV=production: the session cookie is
	// Secure, sent over HTTPS only (.:V11).
	Production bool
}

// ConfigFromEnv reads PORT, CALENDEX_SECRET_KEY and CALENDEX_ENV through
// getenv.
func ConfigFromEnv(getenv func(string) string) Config {
	return Config{
		BaseURL:    "http://localhost:" + cmp.Or(getenv("PORT"), defaultPort),
		SecretKey:  getenv("CALENDEX_SECRET_KEY"),
		Production: getenv("CALENDEX_ENV") == "production",
	}
}

// signingKey is the cookie's HMAC key, derived from the secret; with no
// secret the key is random and sessions end when the process does.
func (c Config) signingKey() []byte { return DeriveKey(c.SecretKey, sessionKeyInfo) }
