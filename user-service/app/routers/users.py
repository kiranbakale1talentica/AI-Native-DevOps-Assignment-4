"""users router — GET /users (JWT-protected via Kong)"""

import logging
from fastapi import APIRouter, HTTPException, Header
from typing import Optional, List

from app import database, auth as auth_util
from jose import JWTError

logger = logging.getLogger(__name__)
router = APIRouter()


@router.get("/users", tags=["Users"])
def list_users(authorization: Optional[str] = Header(default=None)):
    """
    Return all users.
    Protected: Kong JWT plugin enforces token validation upstream.
    The service also performs its own token check as defence-in-depth.
    """
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="Missing Authorization header")

    token = authorization.split(" ", 1)[1]
    try:
        auth_util.decode_access_token(token)
    except JWTError as exc:
        raise HTTPException(status_code=401, detail=f"Invalid token: {exc}")

    users = database.get_all_users()
    return {"users": users, "count": len(users)}
