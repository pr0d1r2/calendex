package booking

import (
	"calendex/internal/auth"
	"cmp"
)

// defaultPort is the go build's root §I port (go C6).
const defaultPort = "3103"

// sealKeyInfo binds the derived key to its one use, the job's sealed
// token, so the secret that keys auth's cookie and calendar's refresh
// token keys nothing else here.
const sealKeyInfo = "calendex booking token"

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

// sealKey is the AES-256 key derived from the secret (auth.DeriveKey);
// with no secret the key is random, so a job queued by another process
// cannot open its token and its mail goes without the link.
func (c Config) sealKey() []byte { return auth.DeriveKey(c.SecretKey, sealKeyInfo) }
