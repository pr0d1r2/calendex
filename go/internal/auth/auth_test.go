package auth

import (
	"calendex/internal/mail"
	"calendex/internal/testdb"
	"context"
	"errors"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/riverqueue/river"
	"github.com/riverqueue/river/riverdriver/riverpgxv5"
	"github.com/riverqueue/river/rivertype"
)

const owner = "owner@example.com"

// Test words goconst wants named.
const (
	loginPath  = "/login"
	adminPath  = "/admin"
	emailField = "email"
	tok        = "tok"
)

var errBoom = errors.New("boom")

// fakeMailer records the magic links auth asks mail to send.
type fakeMailer struct {
	mu   sync.Mutex
	sent []mail.Login
	err  error
}

func (*fakeMailer) OwnerEmail() string { return owner }

func (m *fakeMailer) DeliverLogin(_ context.Context, login mail.Login) error {
	m.mu.Lock()
	defer m.mu.Unlock()

	if m.err != nil {
		return m.err
	}

	m.sent = append(m.sent, login)

	return nil
}

func (m *fakeMailer) logins() []mail.Login {
	m.mu.Lock()
	defer m.mu.Unlock()

	return append([]mail.Login(nil), m.sent...)
}

// fakeJobs records the jobs a handler inserts, or fails with err.
type fakeJobs struct {
	mu   sync.Mutex
	args []river.JobArgs
	err  error
}

func (j *fakeJobs) Insert(
	_ context.Context, args river.JobArgs, _ *river.InsertOpts,
) (*rivertype.JobInsertResult, error) {
	j.mu.Lock()
	defer j.mu.Unlock()

	if j.err != nil {
		return nil, j.err
	}

	j.args = append(j.args, args)

	return &rivertype.JobInsertResult{}, nil
}

func (j *fakeJobs) taken() []river.JobArgs {
	j.mu.Lock()
	defer j.mu.Unlock()

	return append([]river.JobArgs(nil), j.args...)
}

// txDB is a transaction on the package database, rolled back when the
// test ends, so parallel tests never see each other's tokens.
//
//nolint:ireturn // pgx.Tx is pgx's own transaction type, an interface.
func txDB(t *testing.T) pgx.Tx {
	t.Helper()

	pool, _ := testdb.Pool(t)

	tx, err := pool.Begin(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = tx.Rollback(context.Background()) })

	return tx
}

// newAuth is the node over a test transaction and a fake mailer, its
// clock frozen at now.
func newAuth(t *testing.T, now time.Time) (*Auth, *fakeMailer) {
	t.Helper()

	tx := txDB(t)
	mailer := &fakeMailer{}
	a := New(Config{BaseURL: "http://localhost:3103", SecretKey: "test-secret"}, tx, mailer)
	a.now = func() time.Time { return now }

	return a, mailer
}

func TestNewTakesTheConfig(t *testing.T) {
	t.Parallel()

	a := New(Config{BaseURL: "http://localhost:9", SecretKey: "k"}, nil, &fakeMailer{})
	if a.baseURL != "http://localhost:9" || string(a.codec.key) != string(Config{SecretKey: "k"}.signingKey()) {
		t.Fatalf("New() = base %q, key %x; want the config's", a.baseURL, a.codec.key)
	}

	if since := time.Since(a.now()); since < 0 || since > time.Minute {
		t.Fatalf("New().now() is %v from the wall clock; want time.Now", since)
	}
}

func TestAddWorkersLetsAClientWorkTheMagicLinkQueue(t *testing.T) {
	t.Parallel()

	workers := river.NewWorkers()
	New(Config{}, nil, &fakeMailer{}).AddWorkers(workers)

	pool, _ := testdb.Pool(t)

	_, err := river.NewClient(riverpgxv5.New(pool), &river.Config{
		Queues:  map[string]river.QueueConfig{MagicLinkQueue: {MaxWorkers: 1}},
		Workers: workers,
	})
	if err != nil {
		t.Fatalf("river.NewClient() with the auth workers = %v", err)
	}

	err = river.AddWorkerSafely(workers, &magicLinkWorker{})
	if err == nil {
		t.Fatal("AddWorkers() did not register the magic-link worker")
	}
}
