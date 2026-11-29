import psycopg
import pytest

from calendex_analytics import canonical, engine_sql, load_pg


@pytest.fixture(scope="module")
def tiny(dsn):
    with psycopg.connect(dsn) as c:
        load_pg.load(c, "sql_tiny", canonical.FIXTURES / "tiny.parquet")
    return "sql_tiny"


def test_sql_matches_the_expected_answer(conn, tiny):
    assert engine_sql.run(conn, tiny) == canonical.expected()


def test_each_query_file_exists():
    for q in canonical.QUERIES:
        assert (canonical.SQL / f"{q}.sql").is_file()


def test_bad_schema_name_is_refused(conn):
    with pytest.raises(ValueError, match="bad schema"):
        engine_sql.run(conn, "public; --")


def test_cli_prints_canonical_json(dsn, tiny, capsys):
    assert engine_sql.main(["--dsn", dsn, "--schema", tiny]) == 0
    assert capsys.readouterr().out == canonical.dumps(canonical.expected())
