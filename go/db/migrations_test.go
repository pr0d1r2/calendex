package db_test

import (
	"calendex/db"
	"io/fs"
	"testing"
)

func TestMigrationsHoldTheRiverTables(t *testing.T) {
	t.Parallel()

	names, err := fs.Glob(db.Migrations, db.Dir+"/*.sql")
	if err != nil || len(names) == 0 || names[0] != "migrations/00001_river.sql" {
		t.Fatalf("migrations = %v, %v; want migrations/00001_river.sql first", names, err)
	}
}

func TestFSIsRootedAtTheMigrations(t *testing.T) {
	t.Parallel()

	_, err := fs.Stat(db.FS(), "00001_river.sql")
	if err != nil {
		t.Fatalf("FS() lacks 00001_river.sql: %v", err)
	}
}

func TestDigestIsStableAndShort(t *testing.T) {
	t.Parallel()

	first, second := db.Digest(), db.Digest()
	if first != second || len(first) != 16 {
		t.Fatalf("Digest() = %q then %q; want one 16-character value", first, second)
	}
}
