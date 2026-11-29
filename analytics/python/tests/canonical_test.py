import json

import pytest

from calendex_analytics import canonical


def answer(**over):
    base = {q: [] for q in canonical.QUERIES}
    base.update(over)
    return base


def test_normalise_sorts_rows_and_keeps_query_order():
    got = canonical.normalise(answer(q4_reschedules=[[2, 1], [0, 9]]))
    assert list(got) == list(canonical.QUERIES)
    assert got["q4_reschedules"] == [[0, 9], [2, 1]]


def test_whole_floats_become_ints():
    got = canonical.normalise(answer(q3_lead_time=[[1, 2, 3.0, 4.0]]))
    assert got["q3_lead_time"] == [[1, 2, 3, 4]]
    assert all(type(c) is int for c in got["q3_lead_time"][0])


@pytest.mark.parametrize("cell", [1.5, True])
def test_non_integer_cells_are_refused(cell):
    with pytest.raises(ValueError, match="non-integer"):
        canonical.normalise(answer(q4_reschedules=[[cell, 1]]))


def test_missing_query_is_refused():
    partial = answer()
    del partial["q2_cancel_rate"]
    with pytest.raises(ValueError, match="q2_cancel_rate"):
        canonical.normalise(partial)


def test_dumps_is_json_one_query_per_line():
    text = canonical.dumps(answer(q2_cancel_rate=[[1, "2026-02", 1, 0, 0]]))
    assert json.loads(text)["q2_cancel_rate"] == [[1, "2026-02", 1, 0, 0]]
    assert text.splitlines()[2] == '  "q2_cancel_rate": [[1,"2026-02",1,0,0]],'
    assert text.endswith("}\n")


def test_expected_reads_the_fixture():
    got = canonical.expected()
    assert got["q3_lead_time"] == [[1, 6, 3600, 172800], [2, 4, 200, 400], [3, 4, 16, 30]]
