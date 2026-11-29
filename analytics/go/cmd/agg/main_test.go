package main

import (
	"bytes"
	"calendex/analytics/internal/answer"
	"errors"
	"path/filepath"
	"testing"
)

const (
	tiny        = "../../../fixtures/tiny.parquet"
	engine      = "-engine"
	parquetName = "parquet"
)

func TestParquetEnginePrintsTheExpectedAnswer(t *testing.T) {
	var out bytes.Buffer

	err := run(t.Context(), []string{engine, parquetName, "-workers", "2", tiny}, &out)
	if err != nil {
		t.Fatal(err)
	}

	want, err := answer.ReadFile(filepath.Join("..", "..", "..", "fixtures", "expected.json"))
	if err != nil {
		t.Fatal(err)
	}

	text, _ := want.JSON()
	if !bytes.Equal(out.Bytes(), text) {
		t.Errorf("out:\n%s\nwant:\n%s", out.Bytes(), text)
	}
}

func TestUsageErrors(t *testing.T) {
	t.Setenv("SPARK_REMOTE", "")

	for _, args := range [][]string{
		{},
		{tiny},
		{engine, "duckdb", tiny},
		{engine, parquetName},
		{engine, "connect", tiny},
		{"-nope"},
	} {
		err := run(t.Context(), args, &bytes.Buffer{})
		if !errors.Is(err, errUsage) {
			t.Errorf("run(%v) = %v, want usage", args, err)
		}
	}
}

func TestEngineErrorsPassThrough(t *testing.T) {
	missing := filepath.Join(t.TempDir(), "none.parquet")

	err := run(t.Context(), []string{engine, parquetName, missing}, &bytes.Buffer{})
	if err == nil {
		t.Error("missing file: nil error")
	}

	err = run(t.Context(), []string{engine, "connect", "-remote", "not a url", missing}, &bytes.Buffer{})
	if err == nil || errors.Is(err, errUsage) {
		t.Errorf("bad remote: %v", err)
	}
}
