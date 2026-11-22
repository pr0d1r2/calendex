// Package db holds the goose migrations (go C3): the one source of the
// schema, which db/schema.sql records as migrated from empty (root V12).
package db

import (
	"crypto/sha256"
	"embed"
	"encoding/hex"
	"io/fs"
)

// Migrations are the goose SQL files, in version order by name.
//
//go:embed migrations/*.sql
var Migrations embed.FS

// Dir is the directory inside Migrations that goose reads.
const Dir = "migrations"

// Digest names the migrations' content, so a test template database built
// from older migrations is seen as stale.
func Digest() string {
	hash := sha256.New()
	// An embedded FS cannot fail to walk; its files are fixed at build time.
	_ = fs.WalkDir(Migrations, Dir, func(path string, _ fs.DirEntry, _ error) error {
		body, _ := Migrations.ReadFile(path)
		_, _ = hash.Write([]byte(path))
		_, _ = hash.Write(body)

		return nil
	})

	return hex.EncodeToString(hash.Sum(nil))[:16]
}

// FS is Migrations rooted at Dir, the shape goose's provider reads.
func FS() fs.FS {
	// Dir is a fixed, valid path, so Sub cannot fail.
	sub, _ := fs.Sub(Migrations, Dir)

	return sub
}
