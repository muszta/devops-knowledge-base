import redis
from fastapi.testclient import TestClient

from app import main

client = TestClient(main.app)


class FakeRedis:
    """Minimal in-memory stand-in for redis.Redis (only what the app uses)."""

    def __init__(self):
        self.store = {}

    def incr(self, key):
        self.store[key] = self.store.get(key, 0) + 1
        return self.store[key]


class BrokenRedis:
    def incr(self, key):
        raise redis.exceptions.ConnectionError("redis is down")


def test_health_returns_ok():
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_index_increments_visit_counter(monkeypatch):
    monkeypatch.setattr(main, "redis_client", FakeRedis())

    first = client.get("/").json()
    second = client.get("/").json()

    assert first["visits"] == 1
    assert second["visits"] == 2
    assert second["redis"] == "connected"
    assert second["app"] == main.APP_NAME
    assert "hostname" in second


def test_index_works_without_redis(monkeypatch):
    monkeypatch.setattr(main, "redis_client", BrokenRedis())

    response = client.get("/")

    assert response.status_code == 200
    body = response.json()
    assert body["visits"] is None
    assert body["redis"] == "unavailable"
