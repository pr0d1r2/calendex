package auth

import (
	"cmp"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
)

// defaultPort is the go build's root §I port (go C6).
const defaultPort = "3103"

// sessionKeyInfo binds the derived key to its one use, the session cookie.
const sessionKeyInfo = "calendex auth session cookie"

// keyLength is the HMAC-SHA256 key size in bytes.
const keyLength = 32

// Config is the auth node's settings from root §I env, read once at boot.
type Config struct {
	// BaseURL is the magic link's base, http://localhost:$PORT: this local
	// server, never the request Host header (rails auth README).
	BaseURL string
	// SecretKey is CALENDEX_SECRET_KEY, from which the session cookie's
	// signing key is derived; empty means a random key for this process.
	SecretKey string
}

// ConfigFromEnv reads PORT and CALENDEX_SECRET_KEY through getenv.
func ConfigFromEnv(getenv func(string) string) Config {
	return Config{
		BaseURL:   "http://localhost:" + cmp.Or(getenv("PORT"), defaultPort),
		SecretKey: getenv("CALENDEX_SECRET_KEY"),
	}
}

// signingKey derives the cookie's HMAC key from the secret with HKDF, so
// the secret itself signs nothing; with no secret the key is random and
// sessions end when the process does.
func (c Config) signingKey() []byte {
	secret := []byte(c.SecretKey)
	if len(secret) == 0 {
		secret = make([]byte, keyLength)
		_, _ = rand.Read(secret) // crypto/rand.Read never fails (Go 1.24+).
	}

	// HKDF-SHA256 fails only for a length over 255 hashes; 32 bytes is one.
	key, _ := hkdf.Key(sha256.New, secret, nil, sessionKeyInfo, keyLength)

	return key
}
