import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

from fastapi.testclient import TestClient
from ag_ui.core import EventType, RunStartedEvent
from ag_ui.core.types import RunAgentInput
from langgraph.checkpoint.memory import MemorySaver
from langgraph.graph import END, START, StateGraph
from langgraph.runtime import Runtime
from typing import TypedDict

import learner_auth
import main
from db.tools_bridge import LearnerContext
from safe_agui_agent import SafeLangGraphAGUIAgent


def _client_for_tokens():
    async def get_user(token):
        if token not in {"alice", "bob"}:
            return None
        return SimpleNamespace(user=SimpleNamespace(id=token))

    return SimpleNamespace(auth=SimpleNamespace(get_user=AsyncMock(side_effect=get_user)))


def test_learner_routes_reject_missing_and_other_user_credentials():
    fake_db = _client_for_tokens()
    with patch.object(learner_auth, "get_async_client", AsyncMock(return_value=fake_db)):
        client = TestClient(main.app)
        paths = [
            ("get", "/api/learner/me?learner_id=bob", None),
            ("get", "/api/ikigai/bob", None),
            ("post", "/api/learner/bootstrap", {"learner_id": "bob"}),
            ("post", "/api/session/start", {"learner_id": "bob"}),
            ("post", "/api/session/wrap-up", {"learner_id": "bob"}),
            ("post", "/api/resume/save", {"learner_id": "bob", "text": "private"}),
        ]
        for method, path, body in paths:
            kwargs = {"json": body} if body is not None else {}
            assert client.request(method, path, **kwargs).status_code == 401
            assert client.request(
                method, path, headers={"Authorization": "Bearer alice"}, **kwargs
            ).status_code == 403
            assert client.request(
                method, path, headers={"Authorization": "Bearer invalid"}, **kwargs
            ).status_code == 401


def test_authenticated_learner_can_read_own_profile():
    auth_client = _client_for_tokens()
    queries = {}
    rows = {
        "learner_profiles": {
            "display_name": "Alice",
            "xp_total": 12,
            "streak_current": 3,
            "modality_preference": "audio",
            "target_career_cluster": "support",
        },
        "learner_badges": [{"badge_id": "badge"}],
        "learner_competencies": [{"competency": "communication", "strength": 0.6}],
    }
    for table, data in rows.items():
        query = Mock()
        query.select.return_value = query
        query.eq.return_value = query
        query.maybe_single.return_value = query
        query.execute = AsyncMock(return_value=SimpleNamespace(data=data))
        queries[table] = query
    database = Mock()
    database.table.side_effect = lambda name: queries[name]
    with patch.object(learner_auth, "get_async_client", AsyncMock(return_value=auth_client)), \
            patch.object(main, "get_async_client", AsyncMock(return_value=database)):
        response = TestClient(main.app).get(
            "/api/learner/me?learner_id=alice",
            headers={"Authorization": "Bearer alice"},
        )
    assert response.status_code == 200
    assert response.json()["learner_id"] == "alice"
    assert response.json()["name"] == "Alice"
    assert response.json()["xp"] == 12
    assert response.json()["badges_earned"] == ["badge"]
    assert response.json()["competencies"][0]["score"] == 0.6


def test_resume_is_saved_to_existing_work_profile():
    auth_client = _client_for_tokens()
    query = Mock()
    query.upsert.return_value = query
    query.execute = AsyncMock(return_value=SimpleNamespace(data=[]))
    database = Mock()
    database.table.return_value = query
    with patch.object(learner_auth, "get_async_client", AsyncMock(return_value=auth_client)), \
            patch.object(main, "get_async_client", AsyncMock(return_value=database)):
        response = TestClient(main.app).post(
            "/api/resume/save", json={"learner_id": "alice", "text": "resume"},
            headers={"Authorization": "Bearer alice"},
        )
    assert response.status_code == 200
    database.table.assert_called_once_with("work_profiles")
    assert query.upsert.call_args.kwargs["default_to_null"] is False
    assert query.upsert.call_args.args[0]["resume_raw_text"] == "resume"


def test_agent_authenticates_and_isolates_threads_and_runtime():
    fake_db = _client_for_tokens()
    invocations = []

    class FakeAgent:
        def __init__(self, *, learner_context, **kwargs):
            self.context = learner_context

        async def run(self, input_data):
            invocations.append((self.context, input_data.thread_id))
            yield RunStartedEvent(
                type=EventType.RUN_STARTED,
                thread_id=input_data.thread_id,
                run_id=input_data.run_id,
            )

    body = {
        "threadId": "shared",
        "runId": "run",
        "messages": [],
        "tools": [],
        "context": [],
        "forwardedProps": {},
    }
    with patch.object(learner_auth, "get_async_client", AsyncMock(return_value=fake_db)), \
            patch.object(main, "SafeLangGraphAGUIAgent", FakeAgent):
        client = TestClient(main.app)
        assert client.post("/api", json=body).status_code == 401
        for user in ("alice", "bob"):
            assert client.post(
                "/api", json=body, headers={"Authorization": f"Bearer {user}"}
            ).status_code == 200
        alice_context, alice_thread = invocations[0]
        bob_context, bob_thread = invocations[1]
        assert alice_thread != bob_thread
        assert alice_context == LearnerContext("alice", alice_thread)
        assert bob_context == LearnerContext("bob", bob_thread)

        body["threadId"] = alice_thread
        assert client.post(
            "/api", json=body, headers={"Authorization": "Bearer bob"}
        ).status_code == 200
        assert invocations[-1][1] != alice_thread


def test_stream_uses_server_learner_context():
    graph = Mock()
    context = LearnerContext("alice", "thread")
    agent = SafeLangGraphAGUIAgent(name="test", graph=graph, learner_context=context)
    with patch("copilotkit.langgraph_agui_agent.LangGraphAgent.get_stream_kwargs", return_value={}) as parent:
        result = agent.get_stream_kwargs(input={})
    parent.assert_called_once()
    assert result["context"] is context


def test_real_agent_graph_receives_server_context():
    class State(TypedDict, total=False):
        messages: list
        copilotkit: dict

    observed = []

    async def record_context(state: State, runtime: Runtime[LearnerContext]):
        observed.append(runtime.context)
        return {}

    builder = StateGraph(State, context_schema=LearnerContext)
    builder.add_node("record", record_context)
    builder.add_edge(START, "record")
    builder.add_edge("record", END)
    graph = builder.compile(checkpointer=MemorySaver())
    context = LearnerContext("alice", "thread")
    agent = SafeLangGraphAGUIAgent(name="test", graph=graph, learner_context=context)
    input_data = RunAgentInput(
        threadId="thread", runId="run", state={}, messages=[],
        tools=[], context=[], forwardedProps={},
    )

    async def run():
        async for _ in agent.run(input_data):
            pass

    asyncio.run(run())
    assert observed == [context]
