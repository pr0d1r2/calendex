package calendar

import (
	"strings"
	"testing"
)

// .:V10: the refresh token is encrypted at rest with CALENDEX_SECRET_KEY.
func TestSealOpensBackWithTheSameSecret(t *testing.T) {
	t.Parallel()

	sealed := newSealer("secret").seal(fakeRefresh)
	if strings.Contains(sealed, fakeRefresh) {
		t.Fatalf("seal() = %q holds the plain token", sealed)
	}

	plain, err := newSealer("secret").open(sealed)
	if err != nil || plain != fakeRefresh {
		t.Fatalf("open(seal()) = %q, %v; want the token back", plain, err)
	}
}

func TestSealUsesAFreshNonceEachTime(t *testing.T) {
	t.Parallel()

	s := newSealer("secret")
	if first, second := s.seal(fakeRefresh), s.seal(fakeRefresh); first == second {
		t.Fatal("seal() gave the same ciphertext twice; want a random nonce each time")
	}
}

func TestOpenRefusesAnotherSecretsValue(t *testing.T) {
	t.Parallel()

	_, err := newSealer("other").open(newSealer("secret").seal(fakeRefresh))
	if err == nil {
		t.Fatal("open() with another secret succeeded; want an error")
	}
}

func TestOpenRefusesAnAlteredValue(t *testing.T) {
	t.Parallel()

	s := newSealer("secret")
	sealed := []byte(s.seal(fakeRefresh))
	sealed[len(sealed)/2] ^= 1

	_, err := s.open(string(sealed))
	if err == nil {
		t.Fatal("open() of an altered value succeeded; want an error")
	}
}

func TestOpenRefusesAValueThatIsNotBase64(t *testing.T) {
	t.Parallel()

	_, err := newSealer("secret").open("not base64!")
	if err == nil {
		t.Fatal("open(not base64) succeeded; want an error")
	}
}

func TestWithoutASecretTheKeyIsRandomPerSealer(t *testing.T) {
	t.Parallel()

	_, err := newSealer("").open(newSealer("").seal(fakeRefresh))
	if err == nil {
		t.Fatal("two secretless sealers share a key; want a random one each")
	}
}
