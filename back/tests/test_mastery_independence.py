import asyncio
from types import SimpleNamespace
from unittest.mock import Mock, patch

from db import tools_bridge
from db.tools_bridge import LearnerContext


def record(existing, correct=True, prompt_level=10):
    query = Mock()
    query.select.return_value = query
    query.eq.return_value = query
    query.maybe_single.return_value = query
    query.update.return_value = query
    query.execute.return_value = SimpleNamespace(data=existing)
    client = Mock()
    client.table.return_value = query
    runtime = SimpleNamespace(context=LearnerContext("alice", "session", "program"))
    with patch.object(tools_bridge, "db", SimpleNamespace(client=client)):
        asyncio.run(tools_bridge.record_mastery_attempt.coroutine(
            skill_id="skill", chain_step=1, correct=correct,
            prompt_level=prompt_level, runtime=runtime,
        ))
    return query


def test_assisted_streak_does_not_count_as_independent_mastery():
    query = record({
        "id": "row",
        "consecutive_correct": 4,
        "consecutive_independent_correct": 0,
    })
    update = query.update.call_args.args[0]
    assert update["consecutive_independent_correct"] == 1
    assert update["prompt_level"] == 5
    assert update["mastered"] is False
    query.eq.assert_any_call("curriculum_id", "program")


def test_fifth_independent_correct_does_not_award_mastery():
    query = record({
        "id": "row",
        "consecutive_correct": 4,
        "consecutive_independent_correct": 4,
    })
    update = query.update.call_args.args[0]
    assert update["consecutive_independent_correct"] == 5
    assert update["mastered"] is False


def test_existing_mastery_is_preserved():
    query = record({"id": "row", "mastered": True}, correct=False)
    assert query.update.call_args.args[0]["mastered"] is True


def test_visual_scaffold_is_not_recorded_as_independent():
    query = record({"id": "row", "consecutive_independent_correct": 4}, prompt_level=5)
    update = query.update.call_args.args[0]
    assert update["prompt_level"] == 4
    assert update["consecutive_independent_correct"] == 0
