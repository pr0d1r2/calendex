package booking

import (
	"cmp"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
)

// defaultPort is the go build's root §I port (go C6).
const defaultPort = "3103"

// sealKeyInfo binds the derived key to its one use, the job's sealed
// token, so the secret that keys auth's cookie and calendar's refresh
// token keys nothing else here.
const sealKeyInfo = "calendex booking token"

// keyLength is the AES-256 key size in bytes.
const keyLength = 32

// Config is the booking node's settings from root §I env, read once at
// boot.
type Config struct {
	// BaseURL is the booker's /b/:token link base in mail,
	// http://localhost:$PORT: this local server, never the request Host
	// header (rails booking README).
	BaseURL string
	// SecretKey is CALENDEX_SECRET_KEY, from which the key sealing the raw
	// token into the job argument is derived; empty means a random key for
	// this process.
	SecretKey string
}

// ConfigFromEnv reads PORT and CALENDEX_SECRET_KEY through getenv.
func ConfigFromEnv(getenv func(string) string) Config {
	return Config{
		BaseURL:   "http://localhost:" + cmp.Or(getenv("PORT"), defaultPort),
		SecretKey: getenv("CALENDEX_SECRET_KEY"),
	}
}

// sealKey derives the AES-256 key from the secret with HKDF; with no
// secret the key is random, so a job queued by another process cannot
// open its token and its mail goes without the link.
func (c Config) sealKey() []byte {
	secret := []byte(c.SecretKey)
	if len(secret) == 0 {
		secret = make([]byte, keyLength)
		_, _ = rand.Read(secret) // crypto/rand.Read never fails (Go 1.24+).
	}

	// HKDF-SHA256 fails only for a length over 255 hashes; 32 bytes is one.
	key, _ := hkdf.Key(sha256.New, secret, nil, sealKeyInfo, keyLength)

	return key
}
