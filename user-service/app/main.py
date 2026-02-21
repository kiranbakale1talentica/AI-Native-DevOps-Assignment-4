"""
main.py — FastAPI application entry point.
On startup: auto-initializes the SQLite database and seeds default users.
"""

import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.responses import JSONResponse

from app import database
from app.routers import auth as auth_router
from app.routers import users as users_router

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s  %(levelname)-8s  %(name)s  %(message)s",
)
logger = logging.getLogger(__name__)


# ── Lifespan: DB init runs once at startup ───────────────────────────────────
@asynccontextmanager
async def lifespan(app: FastAPI):
    logger.info("Initializing SQLite database...")
    database.init_db()
    logger.info("Database ready.")
    yield
    logger.info("Shutting down.")


# ── Application ──────────────────────────────────────────────────────────────
app = FastAPI(
    title="User Service",
    description="Sample microservice with JWT auth, SQLite, exposed via Kong Gateway.",
    version="1.0.0",
    lifespan=lifespan,
)

# ── Routers ───────────────────────────────────────────────────────────────────
app.include_router(auth_router.router)
app.include_router(users_router.router)


# ── Health endpoint (public — no auth required) ───────────────────────────────
@app.get("/health", tags=["System"])
def health():
    return {"status": "healthy", "service": "user-service"}
