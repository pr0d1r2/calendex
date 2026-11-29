package auth

import (
	"errors"
	"regexp"
	"testing"

	"github.com/riverqueue/river"
)

func runJob(t *testing.T, a *Auth, email string) error {
	t.Helper()

	return (&magicLinkWorker{auth: a}).Work(t.Context(), &river.Job[MagicLinkArgs]{Args: MagicLinkArgs{Email: email}})
}

// go C3: one River queue per job kind, named as the Rails job's.
func TestTheMagicLinkJobRunsOnItsOwnQueue(t *testing.T) {
	t.Parallel()

	args := MagicLinkArgs{}
	if args.Kind() != "auth_magic_link" || args.InsertOpts().Queue != "auth_magic_link" {
		t.Fatalf("MagicLinkArgs kind %q on queue %q; want auth_magic_link on its own queue", args.Kind(),
			args.InsertOpts().Queue)
	}
}

// A link lives 15 minutes (.:V9): 5 attempts, River's backoff about 6
// minutes in all, not River's default 25 that outlive it by days.
func TestTheMagicLinkJobTriesFiveTimes(t *testing.T) {
	t.Parallel()

	if got := (MagicLinkArgs{}).InsertOpts().MaxAttempts; got != 5 {
		t.Fatalf("MagicLinkArgs MaxAttempts = %d; want 5", got)
	}
}

// auth:V1, .:V9: the owner's address, whatever its case or spaces.
func TestTheJobMailsTheOwnerAnAbsoluteLinkOnTheLocalServer(t *testing.T) {
	t.Parallel()

	a, mailer := newAuth(t, noon())

	err := runJob(t, a, " Owner@Example.com ")
	if err != nil {
		t.Fatal(err)
	}

	logins := mailer.logins()
	if len(logins) != 1 || logins[0].Email != owner ||
		!regexp.MustCompile(`^http://localhost:3103/login/[A-Za-z0-9_-]{43}$`).MatchString(logins[0].URL) {
		t.Fatalf("the job mailed %v; want one http://localhost:3103/login/:token link to %s", logins, owner)
	}
}

func TestTheJobMailsTheTokenWhoseDigestItStored(t *testing.T) {
	t.Parallel()

	a, mailer := newAuth(t, noon())

	err := runJob(t, a, owner)
	if err != nil {
		t.Fatal(err)
	}

	if rows := rowsOf(t, a); len(rows) != 1 || rows[0].digest != sha(mailedToken(t, mailer)) {
		t.Fatalf("login_tokens = %+v; want the mailed token's digest", rows)
	}
}

func TestTheJobDoesNothingForAnyOtherAddress(t *testing.T) {
	t.Parallel()

	for _, email := range []string{"stranger@example.com", "", "owner@example.com.evil"} {
		a, mailer := newAuth(t, noon())

		err := runJob(t, a, email)
		if err != nil || len(mailer.logins()) != 0 || len(rowsOf(t, a)) != 0 {
			t.Errorf("job(%q) = %v, mailed %v, %d tokens; want nothing", email, err, mailer.logins(), len(rowsOf(t, a)))
		}
	}
}

func TestTheJobFailsWhenNoTokenCanBeStored(t *testing.T) {
	t.Parallel()

	mailer := &fakeMailer{}
	a := New(Config{}, brokenPool(t), mailer)

	err := runJob(t, a, owner)
	if err == nil || len(mailer.logins()) != 0 {
		t.Fatalf("job with the database down = %v, mailed %v; want an error and no mail", err, mailer.logins())
	}
}

// River retries a failed job; the unused token just expires.
func TestTheJobFailsWhenTheMailIsNotSent(t *testing.T) {
	t.Parallel()

	a, mailer := newAuth(t, noon())
	mailer.err = errBoom

	err := runJob(t, a, owner)
	if !errors.Is(err, errBoom) {
		t.Fatalf("job with mail down = %v; want the mail error, for River to retry", err)
	}
}
