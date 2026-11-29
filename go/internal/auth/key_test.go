package auth

import (
	"bytes"
	"testing"
)

func TestDeriveKeyIsOneKeyPerSecretAndUse(t *testing.T) {
	t.Parallel()

	one, again := DeriveKey("a", "use one"), DeriveKey("a", "use one")
	if len(one) != KeyLength || !bytes.Equal(one, again) {
		t.Fatalf("DeriveKey() = %x then %x; want one 32-byte key per secret and use", one, again)
	}

	for name, other := range map[string][]byte{
		"the secret itself": []byte("a"),
		"another secret":    DeriveKey("b", "use one"),
		"another use":       DeriveKey("a", "use two"),
	} {
		if bytes.Equal(one, other) {
			t.Errorf("DeriveKey() equals %s; want it apart", name)
		}
	}
}

func TestDeriveKeyIsRandomWithoutASecret(t *testing.T) {
	t.Parallel()

	one, two := DeriveKey("", "use"), DeriveKey("", "use")
	if len(one) != KeyLength || bytes.Equal(one, two) {
		t.Fatalf("DeriveKey(\"\") = %x then %x; want two random 32-byte keys", one, two)
	}
}
