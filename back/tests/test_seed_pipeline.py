import asyncio
from unittest.mock import AsyncMock, patch

import pytest

from db.seed_parser import parse_seed_file
from db.seed_pipeline import run_pipeline


def seed(seed_id, question="Question?"):
    return (
        f"SEED_ID: {seed_id}\nSKILL: skill\nSTEP: 1\nSUBJECT: math\n"
        f"DIFFICULTY: 0\nDISCRIMINATION: 1\n\n[QUESTION]\n{question}\n"
        "[ANSWER]\nAnswer\n[EXPLANATION]\nRationale\n"
    )


def test_seed_ids_are_explicit_and_stable_when_reordered(tmp_path):
    path = tmp_path / "seeds.txt"
    path.write_text(seed("first") + "\n\n" + seed("second"), encoding="utf-8")
    assert [item.seed_id for item in parse_seed_file(path)] == ["first", "second"]
    row = parse_seed_file(path)[0].to_dict()
    assert row["question_type"] == "short_answer"
    assert row["correct_rationale"] == "Rationale"
    assert row["discrimination_a"] == 1
    assert "passage_text" in row
    path.write_text(seed("second") + "\n\n" + seed("first"), encoding="utf-8")
    assert [item.seed_id for item in parse_seed_file(path)] == ["second", "first"]
    path.write_text("SKILL: skill\n\n[QUESTION]\nQuestion?", encoding="utf-8")
    with pytest.raises(ValueError, match="SEED_ID"):
        parse_seed_file(path)


def test_duplicate_ids_fail_before_connecting_or_writing(tmp_path):
    (tmp_path / "a.txt").write_text(seed("same"), encoding="utf-8")
    (tmp_path / "b.txt").write_text(seed("same", "Other?"), encoding="utf-8")
    with patch("db.seed_pipeline.get_async_client", new_callable=AsyncMock) as client:
        with pytest.raises(ValueError, match="Duplicate SEED_ID"):
            asyncio.run(run_pipeline(tmp_path))
        client.assert_not_called()
