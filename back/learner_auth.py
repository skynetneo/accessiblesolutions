"""Authenticate learner requests using Supabase Auth."""

from __future__ import annotations

import logging

from fastapi import Header, HTTPException, status
from supabase_auth.errors import AuthError

from db.client import get_async_client

logger = logging.getLogger(__name__)


async def require_learner(
    authorization: str | None = Header(default=None, alias="Authorization"),
) -> str:
    if not authorization:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Authorization header",
            headers={"WWW-Authenticate": "Bearer"},
        )
    scheme, _, token = authorization.partition(" ")
    if scheme.lower() != "bearer" or not token.strip():
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid Authorization header",
            headers={"WWW-Authenticate": "Bearer"},
        )

    client = await get_async_client()
    try:
        response = await client.auth.get_user(token.strip())
    except AuthError as exc:
        if getattr(exc, "status", None) in (400, 401, 403, 404):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid or expired session",
                headers={"WWW-Authenticate": "Bearer"},
            ) from exc
        logger.warning("Supabase authentication failed: %s", exc.name)
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service unavailable",
        ) from exc

    user = response.user if response else None
    if user is None or not user.id:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired session",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return str(user.id)


def require_learner_owner(requested_id: str, learner_id: str) -> None:
    if requested_id != learner_id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Learner does not match authenticated user",
        )
