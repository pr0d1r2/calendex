from calendex_analytics import canonical, engine_pyspark

TINY = str(canonical.FIXTURES / "tiny.parquet")


def test_pyspark_matches_the_expected_answer(spark):
    assert engine_pyspark.run(spark, TINY) == canonical.expected()


def test_session_runs_in_utc_without_ui(spark):
    conf = spark.sparkContext.getConf()
    assert spark.conf.get("spark.sql.session.timeZone") == "UTC"
    assert conf.get("spark.ui.enabled") == "false"


def test_session_ignores_a_foreign_spark_home(spark, monkeypatch):
    monkeypatch.setenv("SPARK_HOME", "/nonexistent")
    assert engine_pyspark.session("local[2]").version == spark.version
    assert spark.version.startswith("4.1.")


def test_frames_keep_the_answer_columns(spark):
    frames = engine_pyspark.frames(spark.read.parquet(TINY))
    assert frames["q1_heatmap"].columns == ["isodow", "hour", "count"]
    assert frames["q2_cancel_rate"].columns == ["event_type_id", "month", "total", "cancelled", "rate_bp"]
    assert frames["q3_lead_time"].columns == ["event_type_id", "bookings", "p50_lead_s", "p95_lead_s"]
    assert frames["q4_reschedules"].columns == ["sequence", "count"]


def test_cli_prints_canonical_json(capsys, tmp_path, monkeypatch):
    monkeypatch.setenv("SPARK_SCRATCH", str(tmp_path))
    assert engine_pyspark.main(["--master", "local[1]", TINY]) == 0
    assert capsys.readouterr().out == canonical.dumps(canonical.expected())
