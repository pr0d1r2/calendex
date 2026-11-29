import json

import numpy as np
import pyarrow.parquet as pq

from calendex_analytics import canonical, generate

# Pinned digest of 2 500 synthetic rows, seed 25 (analytics V3): a change
# here means every published data set changed too.
SYNTHETIC_2500 = "8ef82d49a7c62680f20a6872581077e669b0c1dee1e88a1dedc0de321a5e2426"


def test_tiny_parquet_is_what_the_generator_writes(tmp_path):
    out = tmp_path / "tiny.parquet"
    generate.write_tiny(out)
    assert out.read_bytes() == (canonical.FIXTURES / "tiny.parquet").read_bytes()


def test_tiny_rows_follow_the_json():
    rows = generate.tiny_table().to_pylist()
    first = rows[2]
    assert first["id"] == 3
    assert first["start_at"].isoformat() == "2026-10-25T00:30:00+00:00"
    assert first["created_at"].isoformat() == "2026-10-24T22:30:00+00:00"
    assert first["cancelled_at"].isoformat() == "2026-10-24T22:31:00+00:00"
    assert first["updated_at"] == first["cancelled_at"]
    assert rows[0]["cancelled_at"] is None
    assert rows[0]["updated_at"] == rows[0]["created_at"]
    assert all(len(r["token_sha256"]) == 64 for r in rows)


def test_tiny_keeps_a_sub_second_created_at():
    row = generate.tiny_table().to_pylist()[13]
    assert row["id"] == 14
    assert row["start_at"].isoformat() == "2026-05-06T08:00:00+00:00"
    assert row["created_at"].isoformat() == "2026-05-06T07:59:44.500000+00:00"


def test_synthetic_is_seeded_and_digest_pinned(tmp_path):
    a = generate.write_synthetic(tmp_path / "a.parquet", 2500)
    b = generate.write_synthetic(tmp_path / "b.parquet", 2500)
    assert a["sha256"] == b["sha256"]
    assert a["sha256"] == SYNTHETIC_2500
    assert generate.write_synthetic(tmp_path / "c.parquet", 2500, seed=26)["sha256"] != a["sha256"]


def test_smaller_set_is_a_prefix_batch_wise(tmp_path, monkeypatch):
    monkeypatch.setattr(generate, "BATCH", 100)
    generate.write_synthetic(tmp_path / "small.parquet", 100)
    generate.write_synthetic(tmp_path / "big.parquet", 250)
    small = pq.read_table(tmp_path / "small.parquet")
    big = pq.read_table(tmp_path / "big.parquet")
    assert big.num_rows == 250
    assert big.slice(0, 100).equals(small)
    assert big["id"].to_pylist() == list(range(1, 251))


def test_synthetic_rows_are_plausible():
    table = generate.synthetic_batch(0, 20000, generate.SEED, generate._day_tables())
    start = table["start_at"].cast("int64").to_numpy()
    created = table["created_at"].cast("int64").to_numpy()
    end = table["end_at"].cast("int64").to_numpy()
    assert (created < start).all()
    assert (start < end).all()
    assert (start % 1_000_000 == 0).all()
    cancelled = table["cancelled_at"].is_null().to_numpy(zero_copy_only=False)
    share = 1 - cancelled.mean()
    assert 0.05 < share < 0.25
    assert set(np.unique(table["event_type_id"].to_numpy())) == set(range(1, 9))


def test_cli_writes_manifest(tmp_path, capsys):
    out = tmp_path / "s.parquet"
    assert generate.main(["synthetic", "--rows", "300", str(out)]) == 0
    manifest = json.loads(out.with_suffix(".json").read_text())
    assert manifest["rows"] == 300
    assert manifest["seed"] == generate.SEED
    assert manifest["sha256"] == generate.sha256_file(out) == capsys.readouterr().out.strip()


def test_cli_tiny(tmp_path, capsys):
    out = tmp_path / "t.parquet"
    assert generate.main(["tiny", str(out)]) == 0
    assert capsys.readouterr().out.strip() == generate.sha256_file(out)
