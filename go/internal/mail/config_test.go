package mail

import (
	"errors"
	"testing"
)

func TestConfigFromEnvDefaultsToTheContractOwnerAndMailpit(t *testing.T) {
	got := ConfigFromEnv(func(string) string { return "" })

	want := Config{OwnerEmail: DefaultOwnerEmail, SMTPURL: "smtp://localhost:1025"}
	if got != want {
		t.Fatalf("ConfigFromEnv = %+v, want %+v", got, want)
	}
}

func TestConfigFromEnvReadsTheRootEnv(t *testing.T) {
	env := map[string]string{"CALENDEX_OWNER_EMAIL": "me@example.org", "SMTP_URL": "smtp://mail.test:2525"}

	got := ConfigFromEnv(func(name string) string { return env[name] })

	want := Config{OwnerEmail: "me@example.org", SMTPURL: "smtp://mail.test:2525"}
	if got != want {
		t.Fatalf("ConfigFromEnv = %+v, want %+v", got, want)
	}
}

func TestParseSMTPURLReadsHostAndPort(t *testing.T) {
	got, err := parseSMTPURL("smtp://localhost:1025")
	if err != nil {
		t.Fatal(err)
	}

	want := smtpSettings{host: "localhost", addr: "localhost:1025"}
	if got != want {
		t.Fatalf("parseSMTPURL = %+v, want %+v", got, want)
	}
}

func TestParseSMTPURLReadsDecodedCredentials(t *testing.T) {
	got, err := parseSMTPURL("smtp://me%40x:p%2Fw@mail.test:2525")
	if err != nil {
		t.Fatal(err)
	}

	want := smtpSettings{host: "mail.test", addr: "mail.test:2525", user: "me@x", password: "p/w"}
	if got != want {
		t.Fatalf("parseSMTPURL = %+v, want %+v", got, want)
	}
}

func TestParseSMTPURLDefaultsToPort25(t *testing.T) {
	got, err := parseSMTPURL("smtp://mail.test")
	if err != nil {
		t.Fatal(err)
	}

	if got.addr != "mail.test:25" {
		t.Fatalf("addr = %q, want mail.test:25", got.addr)
	}
}

func TestParseSMTPURLRefusesAMalformedURL(t *testing.T) {
	_, err := parseSMTPURL("smtp://%zz")
	if err == nil {
		t.Fatal("parseSMTPURL accepted a malformed URL")
	}
}

func TestParseSMTPURLRefusesAURLWithoutHost(t *testing.T) {
	_, err := parseSMTPURL("localhost:1025")
	if !errors.Is(err, ErrSMTPURL) {
		t.Fatalf("err = %v, want ErrSMTPURL", err)
	}
}
