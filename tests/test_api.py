"""Unit tests - run locally with SQLite: `pytest -q`"""
import os

os.environ["DATABASE_URL"] = "sqlite:///./test.db"
os.environ["API_KEY"] = "test-key"

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from app.db import Base, engine  # noqa: E402
from app.main import app  # noqa: E402

KEY = {"X-API-Key": "test-key"}
TICKET = {
    "event_name": "Bangkok United vs Buriram United",
    "sport": "Football",
    "venue": "Thammasat Stadium",
    "event_date": "2027-01-17T19:00:00+07:00",
    "section": "A",
    "seat_row": "12",
    "seat_number": 7,
    "price": 850,
}


@pytest.fixture()
def client():
    Base.metadata.drop_all(bind=engine)
    with TestClient(app) as c:
        yield c
    Base.metadata.drop_all(bind=engine)


def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200 and r.json()["database"] == "up"


def test_full_crud_flow(client):
    r = client.post("/tickets", json=TICKET, headers=KEY)
    assert r.status_code == 201
    t = r.json()
    assert t["status"] == "AVAILABLE" and t["price"] == 850.0

    assert client.get(f"/tickets/{t['id']}").json()["seat_number"] == 7
    assert client.get("/tickets", params={"sport": "football"}).json()["total"] == 1

    r = client.put(f"/tickets/{t['id']}", json={"price": 990.5}, headers=KEY)
    assert r.status_code == 200 and r.json()["price"] == 990.5

    r = client.delete(f"/tickets/{t['id']}", headers=KEY)
    assert r.status_code == 204
    assert client.get(f"/tickets/{t['id']}").status_code == 404


def test_purchase_and_double_purchase(client):
    tid = client.post("/tickets", json=TICKET, headers=KEY).json()["id"]
    buyer = {"holder_name": "Somchai Jaidee", "holder_email": "somchai@example.com"}
    r = client.post(f"/tickets/{tid}/purchase", json=buyer, headers=KEY)
    assert r.status_code == 200 and r.json()["status"] == "SOLD"
    assert client.post(f"/tickets/{tid}/purchase", json=buyer, headers=KEY).status_code == 409


def test_duplicate_seat_rejected(client):
    assert client.post("/tickets", json=TICKET, headers=KEY).status_code == 201
    assert client.post("/tickets", json=TICKET, headers=KEY).status_code == 409


def test_writes_require_api_key(client):
    assert client.post("/tickets", json=TICKET).status_code == 401
    assert client.post("/tickets", json=TICKET, headers={"X-API-Key": "wrong"}).status_code == 401


def test_validation(client):
    bad = {**TICKET, "price": -5}
    assert client.post("/tickets", json=bad, headers=KEY).status_code == 422
    sneaky = {**TICKET, "status": "SOLD"}  # mass-assignment attempt
    assert client.post("/tickets", json=sneaky, headers=KEY).status_code == 422


def test_sql_injection_is_harmless(client):
    client.post("/tickets", json=TICKET, headers=KEY)
    r = client.get("/tickets", params={"event": "x' OR '1'='1"})
    assert r.status_code == 200 and r.json()["total"] == 0
    assert client.get("/tickets").json()["total"] == 1
