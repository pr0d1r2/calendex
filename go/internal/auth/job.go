package auth

import (
	"calendex/internal/mail"
	"context"
	"fmt"
	"strings"

	"github.com/riverqueue/river"
)

// MagicLinkQueue is the magic-link job's own queue (go C3: one per kind),
// named as the Rails job's (rails C4).
const MagicLinkQueue = "auth_magic_link"

// MagicLinkArgs is the job POST /login enqueues for every address: only
// the job compares it with the owner's, so the request does the same work
// whoever asks, and the raw token never sits in the job table (.:V9).
type MagicLinkArgs struct {
	Email string `json:"email"`
}

// Kind is the job kind, the same name as its queue.
func (MagicLinkArgs) Kind() string { return MagicLinkQueue }

// magicLinkAttempts bounds the retries of a link that lives 15 minutes
// (.:V9): River's backoff over 5 attempts is about 6 minutes, its default
// 25 would outlive the link by days.
const magicLinkAttempts = 5

// InsertOpts puts the job on MagicLinkQueue with 5 attempts.
func (MagicLinkArgs) InsertOpts() river.InsertOpts {
	return river.InsertOpts{Queue: MagicLinkQueue, MaxAttempts: magicLinkAttempts}
}

// magicLinkWorker issues a token and mails its link when the address is
// the owner's (auth:V1, .:V9); for any other address it does nothing.
type magicLinkWorker struct {
	river.WorkerDefaults[MagicLinkArgs]

	auth *Auth
}

func (w *magicLinkWorker) Work(ctx context.Context, job *river.Job[MagicLinkArgs]) error {
	owner := w.auth.mailer.OwnerEmail()
	if !strings.EqualFold(strings.TrimSpace(job.Args.Email), owner) {
		return nil
	}

	token, err := issue(ctx, w.auth.db, w.auth.now())
	if err != nil {
		return err
	}

	err = w.auth.mailer.DeliverLogin(ctx, mail.Login{Email: owner, URL: w.auth.baseURL + "/login/" + token})
	if err != nil {
		return fmt.Errorf("auth: mail the link: %w", err)
	}

	return nil
}
