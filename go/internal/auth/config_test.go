package auth

import (
	"bytes"
	"testing"
)

func env(values map[string]string) func(string) string {
	return func(key string) string { return values[key] }
}

func TestConfigFromEnvDefaultsToTheGoPort(t *testing.T) {
	t.Parallel()

	cfg := ConfigFromEnv(env(nil))
	if cfg != (Config{BaseURL: "http://localhost:3103"}) {
		t.Fatalf("ConfigFromEnv() = %+v; want base http://localhost:3103, no secret", cfg)
	}
}

func TestConfigFromEnvReadsPortAndSecret(t *testing.T) {
	t.Parallel()

	cfg := ConfigFromEnv(env(map[string]string{"PORT": "4000", "CALENDEX_SECRET_KEY": "s3cret"}))
	if cfg != (Config{BaseURL: "http://localhost:4000", SecretKey: "s3cret"}) {
		t.Fatalf("ConfigFromEnv() = %+v; want PORT and CALENDEX_SECRET_KEY", cfg)
	}
}

func TestConfigFromEnvReadsProduction(t *testing.T) {
	t.Parallel()

	if !ConfigFromEnv(env(map[string]string{"CALENDEX_ENV": "production"})).Production ||
		ConfigFromEnv(env(map[string]string{"CALENDEX_ENV": "development"})).Production {
		t.Fatal("Production follows CALENDEX_ENV=production only")
	}
}

func TestSigningKeyIsDerivedFromTheSecret(t *testing.T) {
	t.Parallel()

	one, two := Config{SecretKey: "a"}.signingKey(), Config{SecretKey: "a"}.signingKey()
	if len(one) != KeyLength || !bytes.Equal(one, two) {
		t.Fatalf("signingKey() = %x then %x; want one 32-byte key per secret", one, two)
	}

	if bytes.Equal(one, []byte("a")) || bytes.Equal(one, Config{SecretKey: "b"}.signingKey()) {
		t.Fatal("signingKey() is the secret itself or the same for another secret")
	}
}

func TestSigningKeyIsRandomWithoutASecret(t *testing.T) {
	t.Parallel()

	one, two := Config{}.signingKey(), Config{}.signingKey()
	if len(one) != KeyLength || bytes.Equal(one, two) {
		t.Fatalf("signingKey() = %x then %x; want two random 32-byte keys", one, two)
	}
}
