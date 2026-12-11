"""Sports Ticketing API - FastAPI service (container 1 of 2).

Reads are public; every write needs the `X-API-Key` header.
"""
import logging
import secrets
import socket
import time
from contextlib import asynccontextmanager
from datetime import datetime, timezone

from fastapi import Depends, FastAPI, HTTPException, Query, Request, Response, status
from fastapi.responses import JSONResponse
from fastapi.security import APIKeyHeader
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError, OperationalError
from sqlalchemy.orm import Session

from app import config
from app.db import database_is_up, get_db, wait_for_db_and_create_tables
from app.models import Ticket, TicketStatus
from app.schemas import TicketCreate, TicketList, TicketOut, TicketPurchase, TicketUpdate

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
log = logging.getLogger("ticketing.api")

STARTED_AT = datetime.now(timezone.utc)
_START_MONOTONIC = time.monotonic()


@asynccontextmanager
async def lifespan(_: FastAPI):
    log.info("Starting Sports Ticketing API v%s on host %s", config.APP_VERSION, socket.gethostname())
    wait_for_db_and_create_tables()
    yield
    log.info("Shutting down")


app = FastAPI(
    title="Sports Ticketing API",
    version=config.APP_VERSION,
    description="CRUD API for sports event tickets. Track B: EC2 + Docker + ECR.",
    lifespan=lifespan,
)


# ---------- error handling ----------
@app.exception_handler(OperationalError)
async def db_unavailable_handler(_: Request, exc: OperationalError):
    """Database down -> a clear 503 instead of a stack trace / 500."""
    log.error("Database unavailable: %s", exc.__class__.__name__)
    return JSONResponse(status_code=503, content={"detail": "Database temporarily unavailable, please retry"})


# ---------- security ----------
api_key_header = APIKeyHeader(name="X-API-Key", auto_error=False, description="Required for POST / PUT / DELETE")


def require_api_key(x_api_key: str | None = Depends(api_key_header)) -> None:
    if not config.API_KEY or not x_api_key or not secrets.compare_digest(x_api_key, config.API_KEY):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Missing or invalid API key")


def _get_or_404(db: Session, ticket_id: int, lock: bool = False) -> Ticket:
    stmt = select(Ticket).where(Ticket.id == ticket_id)
    if lock:
        stmt = stmt.with_for_update()  # row lock so two buyers cannot buy the same seat
    ticket = db.scalars(stmt).first()
    if ticket is None:
        raise HTTPException(status_code=404, detail=f"Ticket {ticket_id} not found")
    return ticket


def _commit(db: Session) -> None:
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=409, detail="That seat already exists for this event")


# ---------- service endpoints ----------
@app.get("/", tags=["service"])
def root():
    return {"service": "sports-ticketing-api", "version": config.APP_VERSION, "docs": "/docs", "health": "/health"}


@app.get("/health/live", tags=["service"])
def liveness():
    """Process is alive (used by the Docker HEALTHCHECK)."""
    return {"status": "alive"}


@app.get("/health", tags=["service"])
def health(response: Response):
    """Readiness: the API is up AND can reach PostgreSQL."""
    db_up = database_is_up()
    if not db_up:
        response.status_code = 503
    return {
        "status": "ok" if db_up else "degraded",
        "database": "up" if db_up else "down",
        "version": config.APP_VERSION,
        "container": socket.gethostname(),
        "started_at": STARTED_AT.isoformat(),
        "uptime_seconds": round(time.monotonic() - _START_MONOTONIC, 1),
    }


# ---------- CRUD: tickets ----------
@app.post("/tickets", response_model=TicketOut, status_code=201, tags=["tickets"],
          dependencies=[Depends(require_api_key)])
def create_ticket(payload: TicketCreate, db: Session = Depends(get_db)):
    ticket = Ticket(**payload.model_dump(), status=TicketStatus.AVAILABLE)
    db.add(ticket)
    _commit(db)
    db.refresh(ticket)
    log.info("Created ticket id=%s event=%r seat=%s-%s-%s", ticket.id, ticket.event_name,
             ticket.section, ticket.seat_row, ticket.seat_number)
    return ticket


@app.get("/tickets", response_model=TicketList, tags=["tickets"])
def list_tickets(
    db: Session = Depends(get_db),
    sport: str | None = Query(default=None, max_length=50),
    status_: TicketStatus | None = Query(default=None, alias="status"),
    event: str | None = Query(default=None, max_length=150, description="Case-insensitive match on event name"),
    limit: int = Query(default=50, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
):
    stmt = select(Ticket)
    if sport:
        stmt = stmt.where(func.lower(Ticket.sport) == sport.lower())
    if status_:
        stmt = stmt.where(Ticket.status == status_)
    if event:
        stmt = stmt.where(Ticket.event_name.ilike(f"%{event}%"))  # bound parameter, not string SQL
    total = db.scalar(select(func.count()).select_from(stmt.subquery()))
    items = db.scalars(stmt.order_by(Ticket.event_date, Ticket.section, Ticket.seat_row, Ticket.seat_number)
                       .limit(limit).offset(offset)).all()
    return {"total": total, "limit": limit, "offset": offset, "items": items}


@app.get("/tickets/{ticket_id}", response_model=TicketOut, tags=["tickets"])
def get_ticket(ticket_id: int, db: Session = Depends(get_db)):
    return _get_or_404(db, ticket_id)


@app.put("/tickets/{ticket_id}", response_model=TicketOut, tags=["tickets"],
         dependencies=[Depends(require_api_key)])
def update_ticket(ticket_id: int, payload: TicketUpdate, db: Session = Depends(get_db)):
    ticket = _get_or_404(db, ticket_id, lock=True)
    changes = payload.model_dump(exclude_unset=True)
    for field, value in changes.items():
        setattr(ticket, field, value)
    if changes.get("status") == TicketStatus.AVAILABLE:  # released back to sale
        ticket.holder_name = ticket.holder_email = None
    _commit(db)
    db.refresh(ticket)
    log.info("Updated ticket id=%s fields=%s", ticket_id, sorted(changes))
    return ticket


@app.post("/tickets/{ticket_id}/purchase", response_model=TicketOut, tags=["tickets"],
          dependencies=[Depends(require_api_key)])
def purchase_ticket(ticket_id: int, payload: TicketPurchase, db: Session = Depends(get_db)):
    ticket = _get_or_404(db, ticket_id, lock=True)
    if ticket.status != TicketStatus.AVAILABLE:
        raise HTTPException(status_code=409, detail=f"Ticket {ticket_id} is {ticket.status.value}, not AVAILABLE")
    ticket.status = TicketStatus.SOLD
    ticket.holder_name = payload.holder_name
    ticket.holder_email = str(payload.holder_email)
    _commit(db)
    db.refresh(ticket)
    log.info("Ticket id=%s SOLD", ticket_id)
    return ticket


@app.delete("/tickets/{ticket_id}", status_code=204, tags=["tickets"],
            dependencies=[Depends(require_api_key)])
def delete_ticket(ticket_id: int, db: Session = Depends(get_db)):
    ticket = _get_or_404(db, ticket_id)
    db.delete(ticket)
    db.commit()
    log.info("Deleted ticket id=%s", ticket_id)
    return Response(status_code=204)
