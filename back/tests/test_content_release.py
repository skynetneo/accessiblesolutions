import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

import pytest

from db.tools_bridge import LearnerContext
from db import tools_bridge
from teams import content_generation as content


def runtime(state):
    return SimpleNamespace(
        state=state,
        context=LearnerContext("alice", "session", "ged"),
        tool_call_id="call",
    )


def test_failed_regeneration_never_caches_or_delivers_seed():
    seed = {"seed_id": "seed", "skill_id": "skill", "chain_step": 1}
    generated = {"question_text": "unvalidated"}
    validation = SimpleNamespace(passed=False)
    fallback = {**seed, "status": "seed_fallback", "cacheable": False}
    regen = SimpleNamespace(regenerate=AsyncMock(return_value=fallback))
    with patch.object(content, "_validator", SimpleNamespace(validate=AsyncMock(return_value=validation))), \
            patch.object(content, "RegenerationLoop", return_value=regen), \
            patch.object(content, "_cache_item") as cache:
        command = asyncio.run(content.validate_item.coroutine(
            runtime=runtime({"current_seed": seed, "generated_item": generated})
        ))
    cache.assert_not_called()
    assert command.update["validation_result"]["passed"] is False
    with pytest.raises(ValueError, match="successful validation"):
        content.deliver_item.func(runtime=runtime(command.update))


def test_delivery_requires_validation_and_accepts_passing_item():
    item = {"skill_id": "skill", "question_text": "question"}
    with pytest.raises(ValueError, match="successful validation"):
        content.deliver_item.func(runtime=runtime({"generated_item": item}))
    delivered = content.deliver_item.func(runtime=runtime({
        "generated_item": item,
        "validation_result": {"passed": True},
    }))
    assert '"question_text": "question"' in delivered
    assert '"is_seed_fallback": false' in delivered


def test_cached_items_must_be_revalidated():
    query = Mock()
    query.select.return_value = query
    query.eq.return_value = query
    query.maybe_single.return_value = query
    query.execute.return_value = SimpleNamespace(data={"content": {"question_text": "cached"}})
    seed = {"seed_id": "seed", "skill_id": "skill", "chain_step": 1}
    client = Mock()
    with patch.object(content, "db", SimpleNamespace(client=client)):
        client.table.return_value = query
        result = content.check_cache.func(
            skill_id="skill", chain_step=1, runtime=runtime({"current_seed": seed})
        )
    assert result.update["validation_result"] == {}
    with pytest.raises(ValueError, match="successful validation"):
        content.deliver_item.func(runtime=runtime(result.update))


def test_generic_curriculum_tools_cannot_self_promote_content():
    assert tools_bridge.save_validated_content not in tools_bridge.CURRICULUM_TOOLS
    with pytest.raises(RuntimeError, match="cannot promote"):
        asyncio.run(tools_bridge.save_validated_content.coroutine(
            item_id="item", skill_id="skill", chain_step=1, item_role="target",
            question_text="question", choices=[], correct_answer="answer",
            correct_rationale="", theme_applied="", freeform_interest="",
            modality_id="", validation_score=1, difficulty_b=0,
            discrimination_a=1, generator_model="generator",
            validator_model="validator", seed_id="seed",
        ))
