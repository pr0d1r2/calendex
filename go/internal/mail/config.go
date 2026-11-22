package mail

import (
	"cmp"
	"errors"
	"fmt"
	"net"
	"net/url"
)

// The defaults of root §I env (rails mail README): the contract suite's
// owner and the local Mailpit (.:C7).
const (
	DefaultOwnerEmail = "owner@example.com"
	DefaultSMTPURL    = "smtp://localhost:1025"
	defaultSMTPPort   = "25"
)

// ErrSMTPURL reports an SMTP_URL that names no host.
var ErrSMTPURL = errors.New("mail: SMTP_URL names no host")

// Config is the mail node's settings from root §I env.
type Config struct {
	OwnerEmail string // CALENDEX_OWNER_EMAIL: sender, owner copies, ORGANIZER.
	SMTPURL    string // SMTP_URL: smtp://[user[:password]@]host[:port].
}

// ConfigFromEnv reads CALENDEX_OWNER_EMAIL and SMTP_URL through getenv,
// with the defaults above for an unset or empty variable.
func ConfigFromEnv(getenv func(string) string) Config {
	return Config{
		OwnerEmail: cmp.Or(getenv("CALENDEX_OWNER_EMAIL"), DefaultOwnerEmail),
		SMTPURL:    cmp.Or(getenv("SMTP_URL"), DefaultSMTPURL),
	}
}

// smtpSettings is where and as whom mail is sent; user is empty when the
// URL names no credentials, and then no AUTH is sent.
type smtpSettings struct {
	host     string
	addr     string
	user     string
	password string
}

// parseSMTPURL reads SMTP_URL, credentials percent-decoded; a URL with no
// port means the SMTP port, 25.
func parseSMTPURL(raw string) (smtpSettings, error) {
	parsed, err := url.Parse(raw)
	if err != nil {
		return smtpSettings{}, fmt.Errorf("mail: SMTP_URL: %w", err)
	}

	host := parsed.Hostname()
	if host == "" {
		return smtpSettings{}, fmt.Errorf("%w: %q", ErrSMTPURL, raw)
	}

	password, _ := parsed.User.Password()

	return smtpSettings{
		host:     host,
		addr:     net.JoinHostPort(host, cmp.Or(parsed.Port(), defaultSMTPPort)),
		user:     parsed.User.Username(),
		password: password,
	}, nil
}
