"""Runtime configuration, read from environment variables only.

No secrets live in the code. On EC2 the values come from the `.env` file that
`scripts/deploy.sh` generates (and which is git-ignored).
"""
import os

DATABASE_URL: str = os.getenv("DATABASE_URL", "sqlite:///./local.db")

# Shared secret required (header `X-API-Key`) for every write operation.
# If it is empty, all writes are refused - a safe default.
API_KEY: str = os.getenv("API_KEY", "")

APP_VERSION: str = os.getenv("APP_VERSION", "1.0.0")

# How long the API waits for the database at start-up before giving up
# (the container restart policy then retries).
DB_CONNECT_RETRIES: int = int(os.getenv("DB_CONNECT_RETRIES", "30"))
DB_CONNECT_DELAY_SECONDS: float = float(os.getenv("DB_CONNECT_DELAY_SECONDS", "2"))
