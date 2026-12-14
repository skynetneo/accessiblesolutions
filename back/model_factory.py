"""Praxis chat model configuration."""

from __future__ import annotations

import os
from pathlib import Path
from typing import Any

from dotenv import load_dotenv
from langchain.chat_models import init_chat_model
from langchain_openai import ChatOpenAI
from pydantic import SecretStr


load_dotenv(Path(__file__).resolve().parent / ".env")
load_dotenv()

DEFAULT_BASE_MODEL = "deepseek/deepseek-v4.1-flash"
DEFAULT_HARD_MODEL = "deepseek/deepseek-v4-pro"
DEFAULT_DEEPSEEK_BASE_URL = "https://api.deepseek.com"
DEFAULT_ZAI_BASE_URL = "https://api.z.ai/api/coding/paas/v4"

ZAI_PROVIDER_KEYS = {"zai", "zhipu", "glm"}


def init_praxis_chat_model(model_name: Any):
    """Initialize a chat model."""
    if not isinstance(model_name, str):
        return model_name

    if _is_deepseek_model(model_name):
        return ChatOpenAI(
            model=_provider_model_id(model_name),
            api_key=SecretStr(_deepseek_api_key()),
            base_url=_deepseek_base_url(),
        )

    if _is_zai_model(model_name):
        return ChatOpenAI(
            model=_provider_model_id(model_name),
            api_key=SecretStr(_zai_api_key()),
            base_url=_zai_base_url(),
        )

    return init_chat_model(model_name)


def model_provider_key(model_name: str) -> str:
    """Return the logical provider key used for cross-provider routing."""
    model_lower = model_name.lower()
    if _is_deepseek_model(model_lower):
        return "deepseek"
    if _is_zai_model(model_lower):
        return "zai"
    return model_lower.split(":", 1)[0].split("/", 1)[0]


def _is_deepseek_model(model_name: str) -> bool:
    normalized = model_name.strip().lower()
    provider = normalized.split(":", 1)[0].split("/", 1)[0]
    return provider == "deepseek" or normalized.startswith("deepseek-")


def _is_zai_model(model_name: str) -> bool:
    normalized = model_name.strip().lower()
    provider = normalized.split(":", 1)[0].split("/", 1)[0]
    return provider in ZAI_PROVIDER_KEYS or normalized.startswith("glm-")


def _zai_api_key() -> str:
    api_key = os.environ.get("ZAI_API_KEY", "").strip()
    # Keep modules importable in tests that never invoke the model. The first
    # real API call will fail authentication if the environment is incomplete.
    return api_key or "missing-zai-api-key"


def _deepseek_api_key() -> str:
    api_key = os.environ.get("DEEPSEEK_API_KEY", "").strip()
    return api_key or "missing-deepseek-api-key"


def _provider_model_id(model_name: str) -> str:
    normalized = model_name.strip()
    if ":" in normalized:
        return normalized.split(":", 1)[1]
    if "/" in normalized:
        return normalized.split("/", 1)[1]
    return normalized


def _deepseek_base_url() -> str:
    return (
        os.environ.get("DEEPSEEK_BASE_URL")
        or os.environ.get("DEEPSEEK_API_BASE")
        or DEFAULT_DEEPSEEK_BASE_URL
    ).rstrip("/")


def _zai_base_url() -> str:
    return (
        os.environ.get("ZAI_BASE_URL")
        or os.environ.get("ZAI_API_BASE")
        or os.environ.get("ZAI__BASE_URL")
        or DEFAULT_ZAI_BASE_URL
    ).rstrip("/")
