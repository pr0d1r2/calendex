"""The one answer shape every engine prints (analytics V1, V2).

An answer maps each query id to its rows; a row is a list of ints, with
the month of q2 as a "YYYY-MM" string. Rows are sorted, so two engines
agree exactly when their JSON is byte-equal.
"""

import json
from pathlib import Path

QUERIES = ("q1_heatmap", "q2_cancel_rate", "q3_lead_time", "q4_reschedules")

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "fixtures"
SQL = ROOT / "sql"
OWNER_TZ = "Europe/Warsaw"


def normalise(answer):
    """Return answer with plain int / str cells and sorted rows."""
    missing = [q for q in QUERIES if q not in answer]
    if missing:
        raise ValueError(f"answer lacks {', '.join(missing)}")
    return {q: sorted([_cell(c) for c in row] for row in answer[q]) for q in QUERIES}


def _cell(value):
    if isinstance(value, str):
        return value
    if isinstance(value, bool) or int(value) != value:
        raise ValueError(f"non-integer cell {value!r}")
    return int(value)


def dumps(answer):
    """Canonical JSON text: one query per line, keys in QUERIES order."""
    norm = normalise(answer)
    lines = [f"  {json.dumps(q)}: {json.dumps(norm[q], separators=(',', ':'))}" for q in QUERIES]
    return "{\n" + ",\n".join(lines) + "\n}\n"


def expected():
    """The hand-worked answer for fixtures/tiny.json."""
    data = json.loads((FIXTURES / "expected.json").read_text())
    return normalise({q: data[q] for q in QUERIES})
