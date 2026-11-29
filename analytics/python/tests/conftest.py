"""Shared test resources: a scratch PostgreSQL database and one local
SparkSession for the whole run (a JVM start costs seconds)."""

import os

import psycopg
import pytest

from calendex_analytics import engine_pyspark, load_pg


@pytest.fixture(scope="session")
def dsn():
    worker = os.environ.get("CALENDEX_WORKER", "")
    default = f"postgresql://postgres@localhost:5432/calendex_analytics_test{worker}"
    url = os.environ.get("ANALYTICS_TEST_DSN", default)
    load_pg.ensure_database(url)
    return url


@pytest.fixture
def conn(dsn):
    with psycopg.connect(dsn) as c:
        yield c


@pytest.fixture(scope="session")
def spark(tmp_path_factory):
    session = engine_pyspark.session("local[2]", str(tmp_path_factory.mktemp("spark")))
    yield session
    session.stop()
