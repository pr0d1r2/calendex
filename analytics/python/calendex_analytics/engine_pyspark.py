"""Engine 3, PySpark on local Spark (analytics §I): the DataFrame API.

The session runs in UTC: Parquet times are instants, and Spark renders
an instant in the session zone, so the owner's wall time is asked for
explicitly with from_utc_timestamp. Spark's own files (warehouse, Derby,
scratch) go under SPARK_SCRATCH, never the working directory.

usage: python -m calendex_analytics.engine_pyspark [--master local[*]] FILE.parquet
"""

import argparse
import os
import sys
import tempfile
from pathlib import Path

from pyspark.sql import SparkSession
from pyspark.sql import functions as F  # noqa: N812 -- PySpark's own convention

from calendex_analytics import canonical


def session(master="local[*]", scratch=None):
    """A local SparkSession in UTC, quiet, with scratch dirs outside the repo."""
    scratch = scratch or os.environ.get("SPARK_SCRATCH") or str(Path(tempfile.gettempdir()) / "calendex-spark")
    os.environ.pop("SPARK_HOME", None)  # this pyspark's own jars, whatever the shell set
    os.environ.setdefault("SPARK_LOCAL_IP", "127.0.0.1")  # never bind the LAN address
    builder = (
        SparkSession.builder.master(master)
        .appName("calendex-analytics")
        .config("spark.sql.session.timeZone", "UTC")
        .config("spark.ui.enabled", "false")
        .config("spark.sql.shuffle.partitions", os.environ.get("SPARK_SHUFFLE_PARTITIONS", "16"))
        .config("spark.driver.memory", os.environ.get("SPARK_DRIVER_MEMORY", "4g"))
        .config("spark.local.dir", f"{scratch}/local")
        .config("spark.sql.warehouse.dir", f"{scratch}/warehouse")
        .config("spark.driver.extraJavaOptions", f"-Dderby.system.home={scratch}/derby")
    )
    spark = builder.getOrCreate()
    spark.sparkContext.setLogLevel("ERROR")
    return spark


def frames(bookings):
    """The four queries as DataFrames over a bookings DataFrame."""
    local = F.from_utc_timestamp("start_at", canonical.OWNER_TZ)
    q1 = (
        bookings.where(F.col("cancelled_at").isNull())
        # weekday(): Monday = 0; dayofweek() would start at Sunday = 1.
        .select((F.weekday(local) + 1).alias("isodow"), F.hour(local).alias("hour"))
        .groupBy("isodow", "hour")
        .count()
    )
    q2 = (
        bookings.groupBy("event_type_id", F.date_format(local, "yyyy-MM").alias("month"))
        .agg(F.count("*").alias("total"), F.count("cancelled_at").alias("cancelled"))
        .withColumn("rate_bp", F.expr("cancelled * 10000 div total"))
    )
    lead = F.unix_seconds("start_at") - F.unix_seconds("created_at")
    # F.percentile interpolates (percentile_cont) and F.percentile_approx
    # is approximate; nearest rank is only reachable as SQL text.
    q3 = (
        bookings.select("event_type_id", lead.alias("lead_s"))
        .groupBy("event_type_id")
        .agg(
            F.count("*").alias("bookings"),
            F.expr("percentile_disc(0.5) WITHIN GROUP (ORDER BY lead_s)").alias("p50_lead_s"),
            F.expr("percentile_disc(0.95) WITHIN GROUP (ORDER BY lead_s)").alias("p95_lead_s"),
        )
    )
    q4 = bookings.groupBy("sequence").count()
    return dict(zip(canonical.QUERIES, (q1, q2, q3, q4), strict=True))


def run(spark, path):
    """Read path once, cache nothing, collect each query -> canonical answer."""
    bookings = spark.read.parquet(str(path))
    answer = {q: [list(row) for row in df.collect()] for q, df in frames(bookings).items()}
    return canonical.normalise(answer)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="calendex_analytics.engine_pyspark")
    parser.add_argument("--master", default="local[*]")
    parser.add_argument("parquet")
    args = parser.parse_args(argv)
    spark = session(args.master)
    try:
        sys.stdout.write(canonical.dumps(run(spark, args.parquet)))
    finally:
        spark.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
