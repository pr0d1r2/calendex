"""Engine 1, PostgreSQL SQL (analytics §I): run sql/q*.sql as written.

usage: python -m calendex_analytics.engine_sql --dsn DSN --schema NAME
"""

import argparse
import re
import sys

import psycopg

from calendex_analytics import canonical


def run(conn, schema):
    """Each query file against schema.bookings -> canonical answer."""
    if not re.fullmatch(r"[a-z][a-z0-9_]*", schema):
        raise ValueError(f"bad schema name {schema!r}")
    answer = {}
    with conn.cursor() as cur:
        cur.execute(f"SET search_path TO {schema}")
        for query in canonical.QUERIES:
            cur.execute((canonical.SQL / f"{query}.sql").read_text())
            answer[query] = [list(row) for row in cur.fetchall()]
    return canonical.normalise(answer)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="calendex_analytics.engine_sql")
    parser.add_argument("--dsn", required=True)
    parser.add_argument("--schema", required=True)
    args = parser.parse_args(argv)
    with psycopg.connect(args.dsn) as conn:
        sys.stdout.write(canonical.dumps(run(conn, args.schema)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
