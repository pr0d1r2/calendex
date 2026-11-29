package booking

import (
	"bytes"
	"calendex/internal/auth"
	"testing"
)

func TestConfigFromEnvDefaultsToTheGoPort(t *testing.T) {
	t.Parallel()

	cfg := ConfigFromEnv(func(string) string { return "" })
	if cfg != (Config{BaseURL: localBase}) {
		t.Fatalf("ConfigFromEnv(empty) = %+v; want the go port, no secret", cfg)
	}
}

func TestConfigFromEnvReadsThePortAndTheSecret(t *testing.T) {
	t.Parallel()

	env := map[string]string{"PORT": "4000", "CALENDEX_SECRET_KEY": "s3cret"}

	cfg := ConfigFromEnv(func(key string) string { return env[key] })
	if cfg != (Config{BaseURL: "http://localhost:4000", SecretKey: "s3cret"}) {
		t.Fatalf("ConfigFromEnv = %+v; want PORT's base and the secret", cfg)
	}
}

func TestTheSealKeyIsDerivedFromTheSecret(t *testing.T) {
	t.Parallel()

	one, again := Config{SecretKey: "a"}.sealKey(), Config{SecretKey: "a"}.sealKey()
	other := Config{SecretKey: "b"}.sealKey()

	if len(one) != auth.KeyLength || !bytes.Equal(one, again) || bytes.Equal(one, other) ||
		bytes.Equal(one, []byte("a")) {
		t.Fatal("sealKey is not a 32-byte key derived from the secret alone")
	}
}

func TestWithoutASecretTheSealKeyIsRandom(t *testing.T) {
	t.Parallel()

	if bytes.Equal(Config{}.sealKey(), Config{}.sealKey()) {
		t.Fatal("two keys without a secret are equal; want random per process")
	}
}
