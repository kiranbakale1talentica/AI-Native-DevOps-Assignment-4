"""auth router — POST /login, GET /verify"""

import logging
from fastapi import APIRouter, HTTPException, Header
from pydantic import BaseModel
from typing import Optional

from app import database, auth as auth_util
from jose import JWTError

logger = logging.getLogger(__name__)
router = APIRouter()


# ── Schemas ─────────────────────────────────────────────────────────────────

class LoginRequest(BaseModel):
    username: str
    password: str


class LoginResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int = auth_util.JWT_EXPIRE_MINUTES * 60


class VerifyResponse(BaseModel):
    valid: bool
    subject: Optional[str] = None
    message: str


# ── Routes ──────────────────────────────────────────────────────────────────

@router.post("/login", response_model=LoginResponse, tags=["Authentication"])
def login(req: LoginRequest):
    """
    Validate credentials against SQLite and return a signed JWT.
    Public endpoint — no Kong auth plugin applied.
    """
    user = database.get_user_by_username(req.username)
    if not user or not auth_util.verify_password(req.password, user["password_hash"]):
        logger.warning("Failed login attempt for username=%s", req.username)
        raise HTTPException(status_code=401, detail="Invalid username or password")

    token = auth_util.create_access_token(
        subject=user["username"],
        extra={"role": user["role"]},
    )
    logger.info("Successful login for username=%s", req.username)
    return LoginResponse(access_token=token)


@router.get("/verify", response_model=VerifyResponse, tags=["Authentication"])
def verify(authorization: Optional[str] = Header(default=None)):
    """
    Validate a JWT from the Authorization header.
    Also acts as an authentication bypass example (no Kong JWT plugin
    on this route — see Phase 9).
    """
    if not authorization or not authorization.lower().startswith("bearer "):
        return VerifyResponse(valid=False, message="No token provided")

    token = authorization.split(" ", 1)[1]
    try:
        payload = auth_util.decode_access_token(token)
        return VerifyResponse(
            valid=True,
            subject=payload.get("sub"),
            message="Token is valid",
        )
    except JWTError as exc:
        logger.debug("Token validation failed: %s", exc)
        return VerifyResponse(valid=False, message=f"Token invalid or expired: {exc}")
