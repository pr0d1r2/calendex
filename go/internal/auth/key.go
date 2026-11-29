package auth

import (
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
)

// KeyLength is a derived key's size in bytes: an HMAC-SHA256 or AES-256
// key.
const KeyLength = 32

// DeriveKey is the key for one use of CALENDEX_SECRET_KEY: HKDF-SHA256
// of secret with info naming the use, so the secret itself keys nothing
// and no two uses share a key. auth's cookie, calendar's refresh token
// and booking's sealed token each pass their own info. An empty secret
// gives a random key, so what it keyed ends with the process; in
// production internal/app refuses to start without one (.:V11).
func DeriveKey(secret, info string) []byte {
	ikm := []byte(secret)
	if len(ikm) == 0 {
		ikm = make([]byte, KeyLength)
		_, _ = rand.Read(ikm) // crypto/rand.Read never fails (Go 1.24+).
	}

	// HKDF-SHA256 fails only for a length over 255 hashes; 32 bytes is one.
	key, _ := hkdf.Key(sha256.New, ikm, nil, info, KeyLength)

	return key
}
