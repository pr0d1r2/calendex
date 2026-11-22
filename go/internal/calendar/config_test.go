package calendar

import "testing"

func TestConfigFromEnvDefaultsToTheLocalFakeGoogle(t *testing.T) {
	t.Parallel()

	got := ConfigFromEnv(func(string) string { return "" })
	want := Config{
		APIBase: "http://localhost:3110", OAuthBase: "http://localhost:3110",
		ClientID: "calendex-local", RedirectURI: redirectURI,
	}
	want.ClientSecret = "calendex-local-secret"

	if got != want {
		t.Fatalf("ConfigFromEnv(empty) = %+v; want %+v", got, want)
	}
}

func TestConfigFromEnvReadsTheGoogleSettingsPortAndSecret(t *testing.T) {
	t.Parallel()

	env := map[string]string{
		"GOOGLE_API_BASE": "http://api", "GOOGLE_OAUTH_BASE": "http://oauth",
		"GOOGLE_CLIENT_ID": "id", "GOOGLE_CLIENT_SECRET": "secret",
		"PORT": "4000", "CALENDEX_SECRET_KEY": "key",
	}
	got := ConfigFromEnv(func(key string) string { return env[key] })
	want := Config{
		APIBase: "http://api", OAuthBase: "http://oauth", ClientID: "id", ClientSecret: "secret",
		RedirectURI: "http://localhost:4000/oauth/callback", SecretKey: "key",
	}

	if got != want {
		t.Fatalf("ConfigFromEnv() = %+v; want %+v", got, want)
	}
}
