"""Load a bookings Parquet file into PostgreSQL (analytics C3).

The table goes into its own schema (one per data set, e.g. ``s1m``), built
from sql/schema.sql, then filled with COPY ... FROM STDIN (CSV) one Parquet
row group at a time, then ANALYZEd. Buffers go back to intervals here.

usage: python -m calendex_analytics.load_pg --dsn DSN --schema NAME FILE.parquet
"""

import argparse
import io
import re
import sys
from pathlib import Path

import psycopg
import pyarrow as pa
import pyarrow.compute as pc
import pyarrow.csv as pcsv
import pyarrow.parquet as pq

from calendex_analytics.canonical import SQL

COLUMNS = (
    "id, event_type_id, start_at, end_at, buffer_before, buffer_after, name, email, answers, tz, "
    "token_sha256, google_event_id, meet_url, cancelled_at, sequence, created_at, updated_at"
)
NAIVE = pa.timestamp("us")


def csv_rows(table):
    """CSV bytes in COLUMNS order: UTC wall times, buffers as intervals."""

    def minutes(name):
        return pc.binary_join_element_wise(pc.cast(table[name], pa.string()), " minutes", "")

    out = []
    for name in table.column_names:
        col = table[name]
        if name.endswith("_min"):
            col = minutes(name)
        elif pa.types.is_timestamp(col.type):
            col = col.cast(NAIVE)
        out.append(col)
    buf = io.BytesIO()
    pcsv.write_csv(pa.table(out, names=table.column_names), buf, pcsv.WriteOptions(include_header=False))
    return buf.getvalue()


def load(conn, schema, path):
    """Recreate schema.bookings from path; return the row count."""
    if not re.fullmatch(r"[a-z][a-z0-9_]*", schema):
        raise ValueError(f"bad schema name {schema!r}")
    with conn.cursor() as cur:
        cur.execute(f"DROP SCHEMA IF EXISTS {schema} CASCADE")
        cur.execute(f"CREATE SCHEMA {schema}")
        cur.execute(f"SET search_path TO {schema}")
        cur.execute((SQL / "schema.sql").read_text())
        source = pq.ParquetFile(path)
        with cur.copy(f"COPY bookings ({COLUMNS}) FROM STDIN (FORMAT csv)") as copy:
            for group in range(source.num_row_groups):
                copy.write(csv_rows(source.read_row_group(group)))
        cur.execute("ANALYZE bookings")
        cur.execute("SELECT count(*) FROM bookings")
        (count,) = cur.fetchone()
    conn.commit()
    return count


def ensure_database(dsn):
    """Create the database DSN names if it does not exist yet."""
    info = psycopg.conninfo.conninfo_to_dict(dsn)
    name = info.pop("dbname")
    admin = psycopg.conninfo.make_conninfo(**info, dbname="postgres")
    with psycopg.connect(admin, autocommit=True) as conn:
        found = conn.execute("SELECT 1 FROM pg_database WHERE datname = %s", (name,)).fetchone()
        if not found:
            conn.execute(f'CREATE DATABASE "{name}"')


def main(argv=None):
    parser = argparse.ArgumentParser(prog="calendex_analytics.load_pg")
    parser.add_argument("--dsn", required=True)
    parser.add_argument("--schema", required=True)
    parser.add_argument("parquet", type=Path)
    args = parser.parse_args(argv)
    ensure_database(args.dsn)
    with psycopg.connect(args.dsn) as conn:
        print(load(conn, args.schema, args.parquet))
    return 0


if __name__ == "__main__":
    sys.exit(main())
