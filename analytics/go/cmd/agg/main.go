// Command agg prints the analytics §I answer for a bookings Parquet file
// with one of the two Go engines:
//
//	agg -engine parquet FILE                         plain Go, streaming
//	agg -engine connect -remote sc://HOST:PORT FILE  Spark Connect
//
// The output is the canonical JSON of analytics V2.
package main

import (
	"calendex/analytics/internal/answer"
	"calendex/analytics/internal/connectagg"
	"calendex/analytics/internal/parquetagg"
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
)

var errUsage = errors.New("usage: agg -engine parquet|connect [-remote sc://host:port] [-workers N] FILE")

func main() {
	err := run(context.Background(), os.Args[1:], os.Stdout)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

type options struct {
	engine, remote, path string
	workers              int
}

func parse(args []string) (options, error) {
	var o options

	flags := flag.NewFlagSet("agg", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	flags.StringVar(&o.engine, "engine", "", "parquet or connect")
	flags.StringVar(&o.remote, "remote", os.Getenv("SPARK_REMOTE"), "Spark Connect server, sc://host:port")
	flags.IntVar(&o.workers, "workers", 0, "parquet workers (0 = GOMAXPROCS)")

	err := flags.Parse(args)
	if err != nil || flags.NArg() != 1 {
		return o, errUsage
	}

	o.path = flags.Arg(0)

	return o, nil
}

func run(ctx context.Context, args []string, stdout io.Writer) error {
	o, err := parse(args)
	if err != nil {
		return err
	}

	var out *answer.Answer

	switch o.engine {
	case "parquet":
		out, err = parquetagg.Run(ctx, o.path, o.workers)
	case "connect":
		out, err = viaConnect(ctx, o)
	default:
		return errUsage
	}

	if err != nil {
		return fmt.Errorf("agg: %w", err)
	}

	text, err := out.JSON()
	if err != nil {
		return fmt.Errorf("agg: %w", err)
	}

	_, err = stdout.Write(text)
	if err != nil {
		return fmt.Errorf("agg: %w", err)
	}

	return nil
}

func viaConnect(ctx context.Context, o options) (*answer.Answer, error) {
	if o.remote == "" {
		return nil, errUsage
	}

	// The server resolves a relative path against its own working
	// directory, not ours.
	path, err := filepath.Abs(o.path)
	if err != nil {
		return nil, fmt.Errorf("agg: %w", err)
	}

	return connectagg.Run(ctx, o.remote, path) //nolint:wrapcheck // run wraps it
}
