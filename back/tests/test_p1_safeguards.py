import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

import pytest
from langchain.messages import HumanMessage

from asses.stealth_processor import StealthProcessor
from curriculum.profile import get_curriculum
from db.client import _SyncProxy
from db.tools_bridge import (
    ASSESSMENT_TEAM_TOOLS,
    COACHING_TEAM_TOOLS,
    LearnerContext,
    log_stealth_observation,
    update_competency_score,
)
from middleware.core import EmploymentStructuralMiddleware, StealthAssessmentMiddleware
from orchestration.streak_engine import StreakEngine, StreakState, _today_str
from teams.assessment import get_next_placement_item, record_placement_response, save_interests


def test_unknown_curriculum_is_not_silently_replaced():
    assert get_curriculum("ged").id == "ged"
    with pytest.raises(ValueError, match="Unknown curriculum"):
        get_curriculum("unregistered")


def test_assessment_rejects_unregistered_curriculum():
    runtime = SimpleNamespace(
        context=LearnerContext("alice", "session", "unregistered"),
        tool_call_id="call",
    )
    with pytest.raises(ValueError, match="Unknown curriculum"):
        save_interests.func(["music"], "reading", "job", runtime)


@pytest.mark.parametrize("method,args", [
    ("fetch_seeds", ("math", "skill")),
    ("fetch_seeds_for_step_range", ("math", "skill", "chain", [1])),
    ("fetch_all_chains", ()),
    ("fetch_chain", ("skill",)),
    ("fetch_cached_items", ("skill",)),
])
def test_curriculum_query_failure_never_retries_unscoped(method, args):
    query = Mock()
    query.select.return_value = query
    query.eq.return_value = query
    query.in_.return_value = query
    query.limit.return_value = query
    query.maybe_single.return_value = query
    query.execute.side_effect = RuntimeError("database unavailable")
    client = Mock()
    client.table.return_value = query
    proxy = _SyncProxy()
    with patch.object(_SyncProxy, "table", client.table):
        with pytest.raises(RuntimeError, match="database unavailable"):
            getattr(proxy, method)(*args, curriculum_id="program")
    client.table.assert_called_once()
    query.eq.assert_any_call("curriculum_id", "program")
    if method == "fetch_seeds_for_step_range":
        query.eq.assert_any_call("chain_id", "chain")


def test_generated_item_write_never_retries_without_curriculum():
    query = Mock()
    query.upsert.return_value = query
    query.execute.side_effect = RuntimeError("database unavailable")
    with patch.object(_SyncProxy, "table", return_value=query) as table:
        with pytest.raises(RuntimeError, match="database unavailable"):
            _SyncProxy().write_generated_item({"curriculum_id": "program"})
    table.assert_called_once()
    query.upsert.assert_called_once()
    assert query.upsert.call_args.args[0]["curriculum_id"] == "program"
    with pytest.raises(ValueError, match="curriculum_id"):
        _SyncProxy().write_generated_item({})


@pytest.mark.parametrize("tool,args", [
    (get_next_placement_item, ()),
    (record_placement_response, ("item", "answer")),
])
def test_placement_items_are_scoped_to_curriculum_and_subject(tool, args):
    query = Mock()
    query.select.return_value = query
    query.eq.return_value = query
    query.maybe_single.return_value = query
    query.execute.return_value = SimpleNamespace(data=None)
    runtime = SimpleNamespace(
        context=LearnerContext("alice", "session", "program"),
        state={"cat_state": {"subject": "math"}},
        tool_call_id="call",
    )
    with patch("db.client._get_sync_client", return_value=SimpleNamespace(table=Mock(return_value=query))):
        asyncio.run(tool.coroutine(*args, runtime))
    query.eq.assert_any_call("subject", "math")
    query.eq.assert_any_call("curriculum_id", "program")


def test_behavioral_inference_is_disabled():
    state = {"messages": [HumanMessage(content="Can I try another way because I made a mistake?")]}
    assert EmploymentStructuralMiddleware().after_model(state, None) is None
    assert StealthAssessmentMiddleware().after_model(state, None) is None
    assert log_stealth_observation not in ASSESSMENT_TEAM_TOOLS + COACHING_TEAM_TOOLS
    assert update_competency_score not in ASSESSMENT_TEAM_TOOLS + COACHING_TEAM_TOOLS
    with pytest.raises(RuntimeError, match="disabled"):
        asyncio.run(StealthProcessor().process_session("alice", "session"))
    with pytest.raises(RuntimeError, match="disabled"):
        asyncio.run(log_stealth_observation.coroutine("engagement", {}, None))
    with pytest.raises(RuntimeError, match="disabled"):
        asyncio.run(update_competency_score.coroutine("initiative", "asked", 0.5, None))


def test_extra_session_does_not_use_behavioral_observations_for_shields():
    engine = StreakEngine()
    state = StreakState(current_streak=2, shields_available=0, last_session_date=_today_str())
    with patch.object(engine, "check_in", AsyncMock(return_value=state)), \
            patch.object(engine, "_persist", AsyncMock()), \
            patch("orchestration.streak_engine.db") as database:
        result = asyncio.run(engine.complete_session("alice"))
    assert result.shields_available == 0
    database.client.table.assert_not_called()
