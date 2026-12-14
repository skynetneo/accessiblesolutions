import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

from fastapi.testclient import TestClient
from ag_ui.core import EventType, RunStartedEvent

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
