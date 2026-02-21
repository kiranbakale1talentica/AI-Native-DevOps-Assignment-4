"""
database.py — SQLite setup, auto-initialization, and seed data.
The database file lives at /app/sqlite.db inside the container.
"""

import sqlite3
import os
import logging
from typing import Optional

logger = logging.getLogger(__name__)

DB_PATH = os.getenv("SQLITE_DB_PATH", "/app/sqlite.db")


def get_connection() -> sqlite3.Connection:
    """Return a per-request SQLite connection with row_factory set."""
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    """
    Auto-create tables and seed default users on first startup.
    Idempotent — safe to call on every boot.
    """
    # Ensure the directory exists (relevant for local dev outside Docker)
    db_dir = os.path.dirname(DB_PATH)
    if db_dir:
        os.makedirs(db_dir, exist_ok=True)

    conn = get_connection()
    try:
        cur = conn.cursor()

        # ── Create users table ──────────────────────────────────────────────
        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS users (
                id            INTEGER PRIMARY KEY AUTOINCREMENT,
                username      TEXT    NOT NULL UNIQUE,
                password_hash TEXT    NOT NULL,
                email         TEXT,
                role          TEXT    NOT NULL DEFAULT 'user',
                created_at    DATETIME DEFAULT CURRENT_TIMESTAMP
            )
            """
        )

        conn.commit()
        logger.info("Database tables ensured.")

        # ── Seed default users (only when table is empty) ───────────────────
        count = cur.execute("SELECT COUNT(*) FROM users").fetchone()[0]
        if count == 0:
            _seed_users(cur)
            conn.commit()
            logger.info("Seed users inserted.")
        else:
            logger.info("Users table already has %d record(s) — skipping seed.", count)

    finally:
        conn.close()


def _seed_users(cur: sqlite3.Cursor) -> None:
    """Insert default admin and regular user with hashed passwords."""
    from app.auth import hash_password  # local import to avoid circular deps

    seed_data = [
        ("admin", hash_password("admin123"), "admin@platform.local", "admin"),
        ("alice",  hash_password("alice123"),  "alice@platform.local",  "user"),
        ("bob",    hash_password("bob123"),    "bob@platform.local",    "user"),
    ]
    cur.executemany(
        "INSERT INTO users (username, password_hash, email, role) VALUES (?, ?, ?, ?)",
        seed_data,
    )


def get_user_by_username(username: str) -> Optional[sqlite3.Row]:
    conn = get_connection()
    try:
        return conn.execute(
            "SELECT * FROM users WHERE username = ?", (username,)
        ).fetchone()
    finally:
        conn.close()


def get_all_users() -> list:
    conn = get_connection()
    try:
        rows = conn.execute(
            "SELECT id, username, email, role, created_at FROM users"
        ).fetchall()
        return [dict(r) for r in rows]
    finally:
        conn.close()
