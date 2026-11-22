package calendar

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
)

// sealKeyInfo binds the derived key to its one use, so the secret that
// also keys auth's session cookie never encrypts anything itself.
const sealKeyInfo = "calendex calendar refresh token"

// sealAAD ties a ciphertext to its column: one moved elsewhere fails Open.
const sealAAD = "calendar_credentials.refresh_token"

// sealKeyLength is an AES-256 key in bytes.
const sealKeyLength = 32

// sealer encrypts the refresh token at rest (calendar §I, .:V10) with
// AES-256-GCM from the standard library, the stack's standard mechanism:
// a random nonce per value, base64url(nonce ‖ ciphertext ‖ tag) stored.
type sealer struct{ aead cipher.AEAD }

// newSealer keys a sealer by HKDF-SHA256 of secret; an empty secret gives
// a random key, so tokens stored by another process cannot be read.
func newSealer(secret string) sealer {
	ikm := []byte(secret)
	if len(ikm) == 0 {
		ikm = make([]byte, sealKeyLength)
		_, _ = rand.Read(ikm) // crypto/rand.Read never fails (Go 1.24+).
	}

	// HKDF-SHA256 fails only for a length over 255 hashes; 32 bytes is one.
	key, _ := hkdf.Key(sha256.New, ikm, nil, sealKeyInfo, sealKeyLength)
	block, _ := aes.NewCipher(key)                 // a 32-byte key is always valid.
	aead, _ := cipher.NewGCMWithRandomNonce(block) // AES's block size is GCM's.

	return sealer{aead: aead}
}

// seal is plain encrypted under a fresh random nonce, as text.
func (s sealer) seal(plain string) string {
	// NewGCMWithRandomNonce draws and prepends the nonce itself: nil is
	// the nonce it requires, which gosec G407 reads as a fixed one.
	sealed := s.aead.Seal(nil, nil, []byte(plain), []byte(sealAAD)) //nolint:gosec // see above.

	return base64.RawURLEncoding.EncodeToString(sealed)
}

// open is the plain text of a sealed value; an error when the value was
// not sealed with this key or was altered.
func (s sealer) open(sealed string) (string, error) {
	raw, err := base64.RawURLEncoding.DecodeString(sealed)
	if err != nil {
		return "", fmt.Errorf("calendar: refresh token is not base64: %w", err)
	}

	plain, err := s.aead.Open(nil, nil, raw, []byte(sealAAD))
	if err != nil {
		return "", fmt.Errorf("calendar: refresh token does not open with this key: %w", err)
	}

	return string(plain), nil
}
