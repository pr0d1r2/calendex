"""Deterministic bookings rows as Parquet (analytics C3, V3).

Two sources, one row shape:
- ``tiny``: fixtures/tiny.json, the parity set (analytics V1);
- ``synthetic``: N seeded rows in batches of BATCH; batch b draws from
  numpy's PCG64 seeded with [seed, b], so a 1M set is the first batch
  of the 10M set with the same seed.

Columns are root V12's bookings columns, except that Parquet has no
interval type: buffers are ``buffer_before_min`` / ``buffer_after_min``
integer minutes (the loader turns them back into intervals). Times are
UTC microseconds, written as zone-adjusted (``isAdjustedToUTC``)
timestamps so Spark reads them as instants, not wall clock.

usage:
  python -m calendex_analytics.generate tiny OUT.parquet
  python -m calendex_analytics.generate synthetic --rows N --seed S OUT.parquet
"""

import argparse
import datetime as dt
import hashlib
import json
import sys
from pathlib import Path
from zoneinfo import ZoneInfo

import numpy as np
import pyarrow as pa
import pyarrow.compute as pc
import pyarrow.parquet as pq

from calendex_analytics.canonical import FIXTURES, OWNER_TZ

BATCH = 1_000_000
ROW_GROUP = 131_072
SEED = 25
US = 1_000_000

TS = pa.timestamp("us", tz="UTC")
SCHEMA = pa.schema(
    [
        ("id", pa.int64(), False),
        ("event_type_id", pa.int64(), False),
        ("start_at", TS, False),
        ("end_at", TS, False),
        ("buffer_before_min", pa.int32(), False),
        ("buffer_after_min", pa.int32(), False),
        ("name", pa.string(), False),
        ("email", pa.string(), False),
        ("answers", pa.string(), False),
        ("tz", pa.string(), False),
        ("token_sha256", pa.string(), False),
        ("google_event_id", pa.string()),
        ("meet_url", pa.string()),
        ("cancelled_at", TS),
        ("sequence", pa.int32(), False),
        ("created_at", TS, False),
        ("updated_at", TS, False),
    ]
)

TZS = ("Europe/Warsaw", "Europe/London", "Europe/Berlin", "America/New_York", "Asia/Tokyo", "UTC")

# Synthetic event types: duration, buffers (minutes), share of bookings,
# base cancellation probability.
DURATION = np.array([15, 30, 30, 45, 60, 60, 90, 120])
BUFFER_BEFORE = np.array([0, 0, 5, 5, 10, 10, 15, 15])
BUFFER_AFTER = np.array([0, 5, 5, 10, 10, 15, 15, 30])
SHARE = np.array([0.25, 0.20, 0.15, 0.10, 0.10, 0.08, 0.07, 0.05])
CANCEL = np.array([0.06, 0.08, 0.10, 0.12, 0.14, 0.16, 0.18, 0.20])

FIRST_DAY = dt.date(2024, 1, 1)
DAYS = (dt.date(2027, 1, 1) - FIRST_DAY).days
HOURS = np.arange(7, 20)
HOUR_SHARE = np.array([1, 4, 8, 9, 8, 5, 6, 8, 8, 7, 5, 3, 1], dtype=float)
SEQ_SHARE = np.array([0.78, 0.14, 0.05, 0.02, 0.007, 0.003])
HEX = np.frombuffer(b"0123456789abcdef", dtype=np.uint8)


def _hex_strings(raw):
    """(n, k) uint8 -> pa.string array of 2k lowercase hex digits each."""
    n, k = raw.shape
    chars = np.empty((n, 2 * k), dtype=np.uint8)
    chars[:, 0::2] = HEX[raw >> 4]
    chars[:, 1::2] = HEX[raw & 15]
    offsets = np.arange(0, 2 * k * (n + 1), 2 * k, dtype=np.int32)
    return pa.Array.from_buffers(pa.string(), n, [None, pa.py_buffer(offsets), pa.py_buffer(chars.tobytes())])


def _timestamps(seconds):
    return pa.array(np.asarray(seconds, dtype=np.int64) * US, type=TS)


def _micros(values):
    """Seconds as integer microseconds; a fractional second (tiny's
    sub-second lead, analytics B3) is rounded to the microsecond."""
    a = np.asarray(values)
    if np.issubdtype(a.dtype, np.integer):
        return a.astype(np.int64) * US
    return np.rint(a.astype(np.float64) * US).astype(np.int64)


def assemble(cols, rng):
    """Build the Parquet table from per-row numpy columns.

    cols: id, event_type_id, start_s, duration_min, buffer_before_min,
    buffer_after_min, lead_s, cancel_after_s (-1 = active), sequence, tz.
    """
    ids = np.asarray(cols["id"], dtype=np.int64)
    n = len(ids)
    start = np.asarray(cols["start_s"], dtype=np.int64)
    created_us = start * US - _micros(cols["lead_s"])
    after = np.asarray(cols["cancel_after_s"], dtype=np.int64)
    cancelled = after >= 0
    cancelled_us = created_us + np.where(cancelled, after, 0) * US
    id_text = pc.cast(pa.array(ids), pa.string())
    return pa.Table.from_arrays(
        [
            pa.array(ids),
            pa.array(np.asarray(cols["event_type_id"], dtype=np.int64)),
            _timestamps(start),
            _timestamps(start + np.asarray(cols["duration_min"], dtype=np.int64) * 60),
            pa.array(np.asarray(cols["buffer_before_min"], dtype=np.int32)),
            pa.array(np.asarray(cols["buffer_after_min"], dtype=np.int32)),
            pc.binary_join_element_wise("Booker ", id_text, ""),
            pc.binary_join_element_wise("booker", id_text, "@example.test", ""),
            pc.fill_null(pa.nulls(n, pa.string()), "{}"),
            pa.array(TZS).take(pa.array(np.asarray(cols["tz"], dtype=np.int32))),
            _hex_strings(rng.integers(0, 256, size=(n, 32), dtype=np.uint8)),
            pc.binary_join_element_wise("evt", id_text, ""),
            pa.nulls(n, pa.string()),
            pa.array(cancelled_us, type=TS, mask=~cancelled),
            pa.array(np.asarray(cols["sequence"], dtype=np.int32)),
            pa.array(created_us, type=TS),
            pa.array(np.where(cancelled, cancelled_us, created_us), type=TS),
        ],
        schema=SCHEMA,
    )


def _epoch(text):
    return int(dt.datetime.fromisoformat(text).replace(tzinfo=dt.UTC).timestamp())


def tiny_table():
    """fixtures/tiny.json as a table (tokens from a PCG64 seeded 0)."""
    data = json.loads((FIXTURES / "tiny.json").read_text())
    types = {t["id"]: t for t in data["event_types"]}
    rows = data["bookings"]

    def col(f):
        return [f(r) for r in rows]

    def kind(key):
        return col(lambda r: types[r["event_type_id"]][key])

    return assemble(
        {
            "id": col(lambda r: r["id"]),
            "event_type_id": col(lambda r: r["event_type_id"]),
            "start_s": col(lambda r: _epoch(r["start_at"])),
            "duration_min": kind("duration_min"),
            "buffer_before_min": kind("buffer_before_min"),
            "buffer_after_min": kind("buffer_after_min"),
            "lead_s": col(lambda r: r["lead_s"]),
            "cancel_after_s": col(lambda r: -1 if r["cancel_after_s"] is None else r["cancel_after_s"]),
            "sequence": col(lambda r: r["sequence"]),
            "tz": col(lambda r: TZS.index(r["tz"])),
        },
        np.random.default_rng(0),
    )


def _day_tables():
    """Per synthetic day: draw weight and owner UTC offset (seconds).

    Hours 7-19 never meet a DST change (01:00 UTC), so the offset at local
    noon holds for every slot of the day.
    """
    zone = ZoneInfo(OWNER_TZ)
    weight = np.empty(DAYS)
    offset = np.empty(DAYS, dtype=np.int64)
    month = np.empty(DAYS, dtype=np.int64)
    for i in range(DAYS):
        day = FIRST_DAY + dt.timedelta(days=i)
        noon = dt.datetime(day.year, day.month, day.day, 12, tzinfo=zone)
        offset[i] = int(noon.utcoffset().total_seconds())
        weight[i] = (1.0, 1.0, 1.0, 1.0, 0.9, 0.25, 0.1)[day.weekday()] * (1 + 0.3 * np.cos(i / 58.0))
        month[i] = day.month
    return weight / weight.sum(), offset, month


def synthetic_batch(batch_no, n, seed, days):
    """Rows batch_no * BATCH + 1 .. + n, drawn from PCG64([seed, batch_no])."""
    weight, offset, month = days
    rng = np.random.default_rng([seed, batch_no])
    ids = np.arange(batch_no * BATCH + 1, batch_no * BATCH + n + 1, dtype=np.int64)
    kind = rng.choice(len(SHARE), size=n, p=SHARE)
    day = rng.choice(DAYS, size=n, p=weight)
    hour = rng.choice(HOURS, size=n, p=HOUR_SHARE / HOUR_SHARE.sum())
    minute = rng.integers(0, 4, size=n) * 15
    start = (np.int64((FIRST_DAY - dt.date(1970, 1, 1)).days) + day) * 86400 + hour * 3600 + minute * 60 - offset[day]
    lead = np.clip(np.exp(rng.normal(np.log(3 * 86400), 1.3, size=n)), 300, 90 * 86400).astype(np.int64)
    summer = np.isin(month[day], (7, 8))
    cancelled = rng.random(size=n) < CANCEL[kind] * np.where(summer, 1.5, 1.0)
    after = np.where(cancelled, (rng.random(size=n) * lead).astype(np.int64), -1)
    return assemble(
        {
            "id": ids,
            "event_type_id": kind + 1,
            "start_s": start,
            "duration_min": DURATION[kind],
            "buffer_before_min": BUFFER_BEFORE[kind],
            "buffer_after_min": BUFFER_AFTER[kind],
            "lead_s": lead,
            "cancel_after_s": after,
            "sequence": rng.choice(len(SEQ_SHARE), size=n, p=SEQ_SHARE),
            "tz": rng.integers(0, len(TZS), size=n),
        },
        rng,
    )


def sha256_file(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def write_tiny(out):
    pq.write_table(tiny_table(), out, compression="zstd")
    return sha256_file(out)


def write_synthetic(out, rows, seed=SEED):
    """Write rows synthetic bookings to out; return the manifest dict."""
    days = _day_tables()
    with pq.ParquetWriter(out, SCHEMA, compression="zstd") as writer:
        for batch_no in range(-(-rows // BATCH)):
            n = min(BATCH, rows - batch_no * BATCH)
            writer.write_table(synthetic_batch(batch_no, n, seed, days), row_group_size=ROW_GROUP)
    return {
        "rows": rows,
        "seed": seed,
        "sha256": sha256_file(out),
        "numpy": np.__version__,
        "pyarrow": pa.__version__,
    }


def main(argv=None):
    parser = argparse.ArgumentParser(prog="calendex_analytics.generate")
    sub = parser.add_subparsers(dest="source", required=True)
    tiny = sub.add_parser("tiny")
    tiny.add_argument("out", type=Path)
    syn = sub.add_parser("synthetic")
    syn.add_argument("--rows", type=int, required=True)
    syn.add_argument("--seed", type=int, default=SEED)
    syn.add_argument("out", type=Path)
    args = parser.parse_args(argv)
    if args.source == "tiny":
        print(write_tiny(args.out))
        return 0
    manifest = write_synthetic(args.out, args.rows, args.seed)
    args.out.with_suffix(".json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(manifest["sha256"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
