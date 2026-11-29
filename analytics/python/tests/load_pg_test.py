import psycopg
import pyarrow as pa
import pytest

from calendex_analytics import canonical, generate, load_pg


def test_csv_rows_turn_buffers_into_intervals_and_times_into_utc_wall_clock():
    line = load_pg.csv_rows(generate.tiny_table().slice(5, 1)).decode().strip()
    cells = line.split(",")
    assert cells[0] == "6"
    assert cells[2] == "2026-06-30 22:15:00.000000"
    assert cells[4:6] == ['"10 minutes"', '"5 minutes"']
    assert cells[12] == ""  # meet_url NULL


def test_load_builds_the_v12_columns(conn):
    count = load_pg.load(conn, "load_test", canonical.FIXTURES / "tiny.parquet")
    assert count == 13
    cols = conn.execute(
        "SELECT column_name, data_type FROM information_schema.columns "
        "WHERE table_schema = 'load_test' AND table_name = 'bookings' ORDER BY ordinal_position"
    ).fetchall()
    assert [c for c, _ in cols] == [c.strip() for c in load_pg.COLUMNS.split(",")]
    assert dict(cols)["buffer_before"] == "interval"
    row = conn.execute("SELECT start_at, buffer_before, cancelled_at FROM load_test.bookings WHERE id = 6").fetchone()
    assert row[0].isoformat() == "2026-06-30T22:15:00"
    assert row[1].total_seconds() == 600
    assert row[2].isoformat() == "2026-06-30T22:11:00"


def test_load_replaces_the_schema(conn):
    load_pg.load(conn, "load_test", canonical.FIXTURES / "tiny.parquet")
    assert load_pg.load(conn, "load_test", canonical.FIXTURES / "tiny.parquet") == 13


def test_bad_schema_name_is_refused(conn):
    with pytest.raises(ValueError, match="bad schema"):
        load_pg.load(conn, "x; DROP", canonical.FIXTURES / "tiny.parquet")


def test_ensure_database_creates_once(dsn):
    name = psycopg.conninfo.conninfo_to_dict(dsn)["dbname"] + "_ensure"
    other = psycopg.conninfo.make_conninfo(dsn, dbname=name)
    admin = psycopg.conninfo.make_conninfo(dsn, dbname="postgres")
    with psycopg.connect(admin, autocommit=True) as c:
        c.execute(f'DROP DATABASE IF EXISTS "{name}"')
    load_pg.ensure_database(other)
    load_pg.ensure_database(other)
    with psycopg.connect(admin, autocommit=True) as c:
        assert c.execute("SELECT 1 FROM pg_database WHERE datname = %s", (name,)).fetchone()
        c.execute(f'DROP DATABASE "{name}"')


def test_cli(dsn, capsys):
    assert load_pg.main(["--dsn", dsn, "--schema", "load_cli", str(canonical.FIXTURES / "tiny.parquet")]) == 0
    assert capsys.readouterr().out.strip() == "13"


def test_timestamp_columns_lose_the_zone_only():
    table = pa.table({"t": pa.array([0], type=pa.timestamp("us", tz="UTC"))})
    assert load_pg.csv_rows(table).decode().strip() == "1970-01-01 00:00:00.000000"
