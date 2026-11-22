// Package testdb gives each test package its own PostgreSQL database
// (root C2, go C5): one template per worker, migrated from empty by goose,
// cloned once per package, since `go test` runs packages in parallel.
package testdb

import (
	"calendex/db"
	"cmp"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/pressly/goose/v3"
)

const (
	defaultServer = "postgres://postgres@localhost:5432"
	prefix        = "calendex_go_test"
	maxIdentifier = 63
	hashLength    = 8
)

//nolint:gochecknoglobals // one clone per test package: go test runs one process per package.
var (
	once     sync.Once
	cloneURL string
	errSetup error
)

// URL is this test package's database, built on first use.
func URL(tb testing.TB) string {
	tb.Helper()
	once.Do(func() {
		cwd, err := os.Getwd()
		if err == nil {
			template := prefix + os.Getenv("CALENDEX_WORKER")
			cloneURL, err = prepare(context.Background(), serverURL(os.Getenv("DATABASE_URL")),
				template, cloneName(template, moduleRoot(), cwd))
		}

		errSetup = err
	})
	must(tb, errSetup)

	return cloneURL
}

// Pool opens a pool on the package database whose Counter sees every
// query, the per-test query budget (go C4); the test's end closes it.
func Pool(tb testing.TB) (*pgxpool.Pool, *Counter) {
	tb.Helper()

	config, err := pgxpool.ParseConfig(URL(tb))
	must(tb, err)

	counter := &Counter{}
	config.ConnConfig.Tracer = counter
	pool, err := pgxpool.NewWithConfig(context.Background(), config)
	must(tb, err)
	tb.Cleanup(pool.Close)

	return pool, counter
}

// Counter counts the queries a pool sends.
type Counter struct{ queries atomic.Int64 }

// TraceQueryStart counts one query.
func (c *Counter) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	c.queries.Add(1)

	return ctx
}

// TraceQueryEnd has nothing to record.
func (*Counter) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

// Count is the number of queries sent so far.
func (c *Counter) Count() int64 { return c.queries.Load() }

func must(tb testing.TB, err error) {
	tb.Helper()

	if err != nil {
		tb.Fatal("testdb:", err)
	}
}

// serverURL is DATABASE_URL without its database, as the Rails test
// environment reads it: tests never touch the database it names.
func serverURL(raw string) string {
	parsed, err := url.Parse(cmp.Or(raw, defaultServer))
	if err != nil {
		return defaultServer
	}

	parsed.Path, parsed.RawPath, parsed.RawQuery = "", "", ""

	return parsed.String()
}

func moduleRoot() string {
	_, file, _, _ := runtime.Caller(0) //nolint:dogsled // only the file name is wanted.

	return filepath.Dir(filepath.Dir(filepath.Dir(file)))
}

// cloneName is the template's name plus the package's path in the module,
// hashed when PostgreSQL's identifier limit would cut it.
func cloneName(template, root, dir string) string {
	rel := strings.TrimPrefix(strings.TrimPrefix(dir, root), string(filepath.Separator))
	rel = strings.TrimPrefix(strings.ReplaceAll(rel, string(filepath.Separator), "_"), "internal_")
	name := template + "_" + rel

	if len(name) > maxIdentifier {
		sum := sha256.Sum256([]byte(name))
		name = name[:maxIdentifier-hashLength-1] + "_" + hex.EncodeToString(sum[:])[:hashLength]
	}

	return name
}

// prepare clones the template into the package's database, rebuilding
// the template first when the migrations changed. An advisory lock lets
// one package at a time do it; closing the admin connection frees it.
func prepare(ctx context.Context, server, template, clone string) (string, error) {
	admin, err := pgx.Connect(ctx, server+"/postgres")
	if err != nil {
		return "", fmt.Errorf("connect: %w", err)
	}
	defer func() { _ = admin.Close(ctx) }()

	err = ensureTemplate(ctx, admin, server, template, db.Digest())
	if err != nil {
		return "", err
	}

	name := pgx.Identifier{clone}.Sanitize()

	return server + "/" + clone, execAll(ctx, admin,
		"DROP DATABASE IF EXISTS "+name+" WITH (FORCE)",
		"CREATE DATABASE "+name+" TEMPLATE "+pgx.Identifier{template}.Sanitize())
}

func ensureTemplate(ctx context.Context, admin *pgx.Conn, server, template, digest string) error {
	var current string

	err := admin.QueryRow(ctx, `SELECT coalesce((SELECT shobj_description(oid, 'pg_database')
		FROM pg_database WHERE datname = $1), '') FROM pg_advisory_lock(hashtext($1))`, template).Scan(&current)
	if err != nil || current == digest {
		return err //nolint:wrapcheck // nil, or pgx's own error said as is.
	}

	name := pgx.Identifier{template}.Sanitize()

	err = execAll(ctx, admin, "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)", "CREATE DATABASE "+name)
	if err != nil {
		return err
	}

	err = migrate(ctx, server+"/"+template)
	if err != nil {
		return err
	}

	return execAll(ctx, admin, "COMMENT ON DATABASE "+name+" IS '"+digest+"'")
}

func migrate(ctx context.Context, target string) error {
	config, err := pgx.ParseConfig(target)
	if err != nil {
		return fmt.Errorf("migrate: %w", err)
	}

	conn := stdlib.OpenDB(*config)
	defer func() { _ = conn.Close() }()

	provider, err := goose.NewProvider(goose.DialectPostgres, conn, db.FS())
	if err == nil {
		_, err = provider.Up(ctx)
	}

	return err //nolint:wrapcheck // goose names the migration that failed.
}

func execAll(ctx context.Context, conn *pgx.Conn, statements ...string) error {
	for _, statement := range statements {
		_, err := conn.Exec(ctx, statement)
		if err != nil {
			return fmt.Errorf("%s: %w", statement, err)
		}
	}

	return nil
}
