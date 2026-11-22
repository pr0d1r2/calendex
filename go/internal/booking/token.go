package booking

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
)

// tokenBytes is the booker token's randomness: 256 bits (.:V9).
const tokenBytes = 32

// sealPurpose is the additional data every sealed token is bound to, as
// Rails' MessageEncryptor purpose `booking/token`.
const sealPurpose = "booking/token"

// newToken is a fresh raw token: unpadded base64url of 32 random bytes,
// as Rails' SecureRandom.urlsafe_base64(32).
func newToken() string {
	raw := make([]byte, tokenBytes)
	_, _ = rand.Read(raw) // crypto/rand.Read never fails (Go 1.24+).

	return base64.RawURLEncoding.EncodeToString(raw)
}

// digest is the hex SHA-256 the bookings table keeps of a token (.:V9).
func digest(token string) string {
	sum := sha256.Sum256([]byte(token))

	return hex.EncodeToString(sum[:])
}

// sealer carries the raw token through the job table encrypted and
// authenticated (AES-256-GCM, random nonce), never in the clear: the
// standard-library counterpart of Rails' MessageEncryptor.
type sealer struct{ aead cipher.AEAD }

func newSealer(key []byte) sealer {
	// A 32-byte key always makes an AES block and a GCM.
	block, _ := aes.NewCipher(key)
	aead, _ := cipher.NewGCMWithRandomNonce(block)

	return sealer{aead: aead}
}

// seal is the token encrypted, as unpadded base64url.
func (s sealer) seal(token string) string {
	// G407: NewGCMWithRandomNonce draws the nonce itself; nil is its API.
	sealed := s.aead.Seal(nil, nil, []byte(token), []byte(sealPurpose)) //nolint:gosec // see above.

	return base64.RawURLEncoding.EncodeToString(sealed)
}

// unseal is the token of a sealed value; false for anything forged,
// sealed under another key, or empty.
func (s sealer) unseal(sealed string) (string, bool) {
	raw, err := base64.RawURLEncoding.DecodeString(sealed)
	if err != nil {
		return "", false
	}

	token, err := s.aead.Open(nil, nil, raw, []byte(sealPurpose))
	if err != nil {
		return "", false
	}

	return string(token), true
}
