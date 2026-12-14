"""DeepSeek models for light routing and higher-quality replies."""
from __future__ import annotations

import os
from typing import Literal

from model_factory import (
    DEFAULT_BASE_MODEL,
    DEFAULT_HARD_MODEL,
    init_praxis_chat_model,
)

Tier = Literal["routing", "reply"]


def get_model(tier: Tier = "reply"):
    """Return the DeepSeek model assigned to the given task tier."""
    if tier == "routing":
        model_name = os.environ.get("DEEPSEEK_ROUTING_MODEL", DEFAULT_BASE_MODEL)
    else:
        model_name = os.environ.get("DEEPSEEK_REPLY_MODEL", DEFAULT_HARD_MODEL)
    return init_praxis_chat_model(model_name)


ROUTING_MODEL = get_model("routing")
REPLY_MODEL = get_model("reply")
