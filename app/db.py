import logging
import time

from sqlalchemy import create_engine, text
from sqlalchemy.orm import DeclarativeBase, sessionmaker

from app import config

log = logging.getLogger("ticketing.db")

_is_sqlite = config.DATABASE_URL.startswith("sqlite")

engine = create_engine(
    config.DATABASE_URL,
    pool_pre_ping=True,  # drop dead connections after a DB restart
    connect_args={"check_same_thread": False} if _is_sqlite else {"connect_timeout": 3},
)
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


class Base(DeclarativeBase):
    pass


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def database_is_up() -> bool:
    try:
        with engine.connect() as conn:
            conn.execute(text("SELECT 1"))
        return True
    except Exception:  # noqa: BLE001 - any failure means "not reachable"
        return False


def wait_for_db_and_create_tables() -> None:
    """Block until the database answers, then create tables if missing."""
    from app import models  # noqa: F401  (register models on Base)

    for attempt in range(1, config.DB_CONNECT_RETRIES + 1):
        if database_is_up():
            Base.metadata.create_all(bind=engine)
            log.info("Database reachable; schema ready (attempt %d)", attempt)
            return
        log.warning("Database not reachable yet (attempt %d/%d)", attempt, config.DB_CONNECT_RETRIES)
        time.sleep(config.DB_CONNECT_DELAY_SECONDS)
    raise RuntimeError("Database never became reachable - exiting so the container restarts")
