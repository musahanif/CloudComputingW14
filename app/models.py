import enum
from datetime import datetime
from decimal import Decimal

from sqlalchemy import DateTime, Enum, Numeric, String, UniqueConstraint, func
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base


class TicketStatus(str, enum.Enum):
    AVAILABLE = "AVAILABLE"
    SOLD = "SOLD"
    CANCELLED = "CANCELLED"


class Ticket(Base):
    """One seat for one sports event. The single entity of this project."""

    __tablename__ = "tickets"
    __table_args__ = (
        # The same seat can never be listed twice for the same event.
        UniqueConstraint("event_name", "event_date", "section", "seat_row", "seat_number", name="uq_ticket_seat"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    event_name: Mapped[str] = mapped_column(String(150), index=True)
    sport: Mapped[str] = mapped_column(String(50), index=True)
    venue: Mapped[str] = mapped_column(String(150))
    event_date: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    section: Mapped[str] = mapped_column(String(20))
    seat_row: Mapped[str] = mapped_column(String(10))
    seat_number: Mapped[int]
    price: Mapped[Decimal] = mapped_column(Numeric(10, 2))
    status: Mapped[TicketStatus] = mapped_column(
        Enum(TicketStatus, name="ticket_status"), default=TicketStatus.AVAILABLE, index=True
    )
    holder_name: Mapped[str | None] = mapped_column(String(100), default=None)
    holder_email: Mapped[str | None] = mapped_column(String(254), default=None)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now())
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )
