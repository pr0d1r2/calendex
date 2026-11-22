package booking

import (
	"encoding/base64"
	"regexp"
	"strings"
	"testing"
)

func TestATokenIs256RandomBitsUrlsafeBase64(t *testing.T) {
	t.Parallel()

	token := newToken()
	raw, err := base64.RawURLEncoding.DecodeString(token)

	if err != nil || len(raw) != 32 || !regexp.MustCompile(`^[A-Za-z0-9_-]{43}$`).MatchString(token) {
		t.Fatalf("newToken = %q; want 43 urlsafe base64 characters of 32 bytes", token)
	}

	if newToken() == token {
		t.Fatal("newToken twice is the same token")
	}
}

func TestATokenDigestsToTheHexSHA256(t *testing.T) {
	t.Parallel()

	// sha256("abc"), FIPS 180-2 appendix B.1.
	if got := digest("abc"); got != "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" {
		t.Fatalf("digest(abc) = %s", got)
	}
}

func TestASealedTokenHidesItAndOpensToIt(t *testing.T) {
	t.Parallel()

	s := newSealer(Config{SecretKey: "k"}.sealKey())
	sealed := s.seal("the-raw-token")

	if strings.Contains(sealed, "the-raw-token") || sealed == s.seal("the-raw-token") {
		t.Fatalf("seal = %q; want ciphertext under a fresh nonce", sealed)
	}

	if token, ok := s.unseal(sealed); !ok || token != "the-raw-token" {
		t.Fatalf("unseal = %q, %v; want the token", token, ok)
	}
}

func TestAnythingForgedOrEmptyDoesNotOpen(t *testing.T) {
	t.Parallel()

	s := newSealer(Config{SecretKey: "k"}.sealKey())
	other := newSealer(Config{SecretKey: "other"}.sealKey())

	for name, sealed := range map[string]string{
		"empty": "", "not base64": "%%%", "forged": base64.RawURLEncoding.EncodeToString([]byte("forged-forged-forged")),
		"another key": other.seal("the-raw-token"),
	} {
		if token, ok := s.unseal(sealed); ok || token != "" {
			t.Errorf("unseal(%s) = %q, %v; want nothing", name, token, ok)
		}
	}
}
