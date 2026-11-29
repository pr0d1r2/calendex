package auth

import (
	"calendex/internal/auth/queries"
	"calendex/internal/mail"
	"context"
	"net/http"
	"time"

	"github.com/riverqueue/river"
	"github.com/riverqueue/river/rivertype"
)

// Mailer is what auth needs of the mail node: the owner's address and a
// way to send them the link. *mail.Mailer is one.
type Mailer interface {
	OwnerEmail() string
	DeliverLogin(ctx context.Context, login mail.Login) error
}

// Jobs inserts River jobs; *river.Client[pgx.Tx] is one.
type Jobs interface {
	Insert(ctx context.Context, args river.JobArgs, opts *river.InsertOpts) (*rivertype.JobInsertResult, error)
}

// Auth is the auth node: its routes, the session middleware and the
// magic-link worker, over one database and one mailer.
type Auth struct {
	db      queries.DBTX
	mailer  Mailer
	baseURL string
	codec   codec
	origins *http.CrossOriginProtection
	now     func() time.Time
}

// New is the auth node for cfg, storing tokens in db and mailing with
// mailer; cfg is read once at boot (ConfigFromEnv).
func New(cfg Config, db queries.DBTX, mailer Mailer) *Auth {
	return &Auth{
		db:      db,
		mailer:  mailer,
		baseURL: cfg.BaseURL,
		codec:   codec{key: cfg.signingKey(), secure: cfg.Production},
		origins: http.NewCrossOriginProtection(),
		now:     time.Now,
	}
}

// AddWorkers registers the magic-link worker; its queue is MagicLinkQueue.
func (a *Auth) AddWorkers(workers *river.Workers) {
	river.AddWorker(workers, &magicLinkWorker{auth: a})
}
