from datetime import datetime
from decimal import Decimal

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_serializer

from app.models import TicketStatus

CODE = r"^[A-Za-z0-9-]+$"  # section / row codes: letters, digits, hyphen


class TicketCreate(BaseModel):
    # extra="forbid": unknown fields (e.g. "status": "SOLD") are rejected with 422,
    # so a client cannot sneak in fields it is not allowed to set.
    model_config = ConfigDict(extra="forbid")

    event_name: str = Field(min_length=3, max_length=150, examples=["Bangkok United vs Buriram United"])
    sport: str = Field(min_length=2, max_length=50, examples=["Football"])
    venue: str = Field(min_length=2, max_length=150, examples=["Thammasat Stadium"])
    event_date: datetime = Field(examples=["2027-01-17T19:00:00+07:00"])
    section: str = Field(min_length=1, max_length=20, pattern=CODE, examples=["A"])
    seat_row: str = Field(min_length=1, max_length=10, pattern=CODE, examples=["12"])
    seat_number: int = Field(ge=1, le=10000, examples=[7])
    price: Decimal = Field(ge=0, le=100000, max_digits=10, decimal_places=2, examples=[850.00])


class TicketUpdate(BaseModel):
    """Partial update: send only the fields you want to change."""

    model_config = ConfigDict(extra="forbid")

    event_name: str | None = Field(default=None, min_length=3, max_length=150)
    sport: str | None = Field(default=None, min_length=2, max_length=50)
    venue: str | None = Field(default=None, min_length=2, max_length=150)
    event_date: datetime | None = None
    section: str | None = Field(default=None, min_length=1, max_length=20, pattern=CODE)
    seat_row: str | None = Field(default=None, min_length=1, max_length=10, pattern=CODE)
    seat_number: int | None = Field(default=None, ge=1, le=10000)
    price: Decimal | None = Field(default=None, ge=0, le=100000, max_digits=10, decimal_places=2)
    status: TicketStatus | None = None


class TicketPurchase(BaseModel):
    model_config = ConfigDict(extra="forbid")

    holder_name: str = Field(min_length=2, max_length=100, examples=["Somchai Jaidee"])
    holder_email: EmailStr = Field(examples=["somchai@example.com"])


class TicketOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    event_name: str
    sport: str
    venue: str
    event_date: datetime
    section: str
    seat_row: str
    seat_number: int
    price: Decimal
    status: TicketStatus
    holder_name: str | None
    holder_email: str | None
    created_at: datetime | None
    updated_at: datetime | None

    @field_serializer("price")
    def _price_as_number(self, v: Decimal) -> float:
        return float(v)


class TicketList(BaseModel):
    total: int
    limit: int
    offset: int
    items: list[TicketOut]
