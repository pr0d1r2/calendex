package testdb

import (
	"context"
	"errors"
	"os"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"
)

const unreachable = "postgres://postgres@127.0.0.1:1"

var errBoom = errors.New("boom")

func TestPoolReachesThePackageDatabaseAndCountsQueries(t *testing.T) {
	t.Parallel()

	pool, counter := Pool(t)

	var name string

	err := pool.QueryRow(context.Background(), "SELECT current_database()").Scan(&name)
	if err != nil || !strings.HasSuffix(name, "_testdb") {
		t.Fatalf("current_database() = %q, %v; want the testdb package's clone", name, err)
	}

	if counter.Count() != 1 {
		t.Fatalf("Count() = %d; want 1", counter.Count())
	}
}

func TestTheCloneHoldsTheMigratedSchema(t *testing.T) {
	t.Parallel()

	pool, _ := Pool(t)

	var tables int

	err := pool.QueryRow(context.Background(),
		"SELECT count(*) FROM pg_tables WHERE tablename IN ('river_job', 'goose_db_version')").Scan(&tables)
	if err != nil || tables != 2 {
		t.Fatalf("migrated tables = %d, %v; want river_job and goose_db_version", tables, err)
	}
}

type recorder struct {
	testing.TB

	failed bool
}

func (*recorder) Helper() {}

func (r *recorder) Fatal(...any) { r.failed = true }

func TestMustFailsTheTestOnError(t *testing.T) {
	t.Parallel()

	rec := &recorder{TB: t}
	must(rec, nil)

	if rec.failed {
		t.Fatal("must(nil) failed the test")
	}

	must(rec, errBoom)

	if !rec.failed {
		t.Fatal("must(err) did not fail the test")
	}
}

func TestServerURLDropsTheDatabase(t *testing.T) {
	t.Parallel()

	cases := map[string]string{
		"":                                  defaultServer,
		"postgres://u@h:5/calendex?ssl=off": "postgres://u@h:5",
		"postgres://%zz":                    defaultServer,
	}
	for raw, want := range cases {
		if got := serverURL(raw); got != want {
			t.Errorf("serverURL(%q) = %q; want %q", raw, got, want)
		}
	}
}

func TestModuleRootHoldsGoMod(t *testing.T) {
	t.Parallel()

	_, err := os.Stat(moduleRoot() + "/go.mod")
	if err != nil {
		t.Fatalf("moduleRoot() = %q: %v", moduleRoot(), err)
	}
}

func TestCloneNameFollowsThePackagePath(t *testing.T) {
	t.Parallel()

	if got := cloneName("calendex_go_test", "/m", "/m/internal/web"); got != "calendex_go_test_web" {
		t.Errorf("cloneName = %q; want calendex_go_test_web", got)
	}

	if got := cloneName("calendex_go_test", "/m", "/m/cmd/calendex"); got != "calendex_go_test_cmd_calendex" {
		t.Errorf("cloneName = %q; want calendex_go_test_cmd_calendex", got)
	}

	long := cloneName(strings.Repeat("w", 60), "/m", "/m/internal/availability")
	if len(long) != maxIdentifier || !strings.HasPrefix(long, strings.Repeat("w", 54)+"_") {
		t.Errorf("cloneName = %q (%d); want 63 characters ending in a hash", long, len(long))
	}
}

func TestPrepareRefusesAnUnreachableServer(t *testing.T) {
	t.Parallel()

	_, err := prepare(context.Background(), unreachable, "t", "c")
	if err == nil || !strings.HasPrefix(err.Error(), "connect:") {
		t.Fatalf("prepare() = %v; want a connect error", err)
	}
}

func admin(t *testing.T) *pgx.Conn {
	t.Helper()

	conn, err := pgx.Connect(context.Background(), serverURL(os.Getenv("DATABASE_URL"))+"/postgres")
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = conn.Close(context.Background()) })

	return conn
}

func TestPrepareStopsWhenTheTemplateCannotBeRead(t *testing.T) {
	t.Parallel()

	conn := admin(t)
	_ = conn.Close(context.Background())

	err := ensureTemplate(context.Background(), conn, unreachable, "t", "d")
	if err == nil {
		t.Fatal("ensureTemplate() on a closed connection succeeded")
	}
}

func TestEnsureTemplateRefusesToDropASystemTemplate(t *testing.T) {
	t.Parallel()

	err := ensureTemplate(context.Background(), admin(t), unreachable, "template0", "d")
	if err == nil || !strings.Contains(err.Error(), "DROP DATABASE") {
		t.Fatalf("ensureTemplate(template0) = %v; want the DROP refused", err)
	}
}

func TestEnsureTemplateReportsAFailedMigration(t *testing.T) {
	t.Parallel()

	name := prefix + os.Getenv("CALENDEX_WORKER") + "_broken"

	err := ensureTemplate(context.Background(), admin(t), "postgres://%zz", name, "d")
	if err == nil || !strings.HasPrefix(err.Error(), "migrate:") {
		t.Fatalf("ensureTemplate() = %v; want a migrate error", err)
	}

	_, _ = admin(t).Exec(context.Background(), "DROP DATABASE IF EXISTS "+pgx.Identifier{name}.Sanitize())
}

// The package template may already be current, so this builds its own.
func TestEnsureTemplateBuildsAndMarksAStaleTemplate(t *testing.T) {
	t.Parallel()

	name := prefix + os.Getenv("CALENDEX_WORKER") + "_rebuild"
	conn := admin(t)
	server := serverURL(os.Getenv("DATABASE_URL"))

	t.Cleanup(func() { _, _ = conn.Exec(context.Background(), "DROP DATABASE IF EXISTS "+name+" WITH (FORCE)") })

	err := ensureTemplate(context.Background(), conn, server, name, "fresh")
	if err != nil {
		t.Fatalf("ensureTemplate() = %v", err)
	}

	var comment string

	err = conn.QueryRow(context.Background(),
		"SELECT shobj_description(oid, 'pg_database') FROM pg_database WHERE datname = $1", name).Scan(&comment)
	if err != nil || comment != "fresh" {
		t.Fatalf("template comment = %q, %v; want the digest", comment, err)
	}
}

func TestTraceQueryEndRecordsNothing(t *testing.T) {
	t.Parallel()

	counter := &Counter{}
	counter.TraceQueryEnd(context.Background(), nil, pgx.TraceQueryEndData{})

	if counter.Count() != 0 {
		t.Fatalf("Count() = %d after TraceQueryEnd; want 0", counter.Count())
	}
}

func TestPrepareStopsOnATemplateError(t *testing.T) {
	t.Parallel()

	_, err := prepare(context.Background(), serverURL(os.Getenv("DATABASE_URL")), "template0", "c")
	if err == nil {
		t.Fatal("prepare(template0) succeeded")
	}
}
