"""Tiny FastAPI app with a Redis-backed visit counter.

Configuration comes from environment variables so the same image runs
locally, in Docker Compose and in Kubernetes (via a ConfigMap).
"""

import os
import socket

import redis
from fastapi import FastAPI

APP_NAME = os.getenv("APP_NAME", "devops-demo-app")
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
REDIS_HOST = os.getenv("REDIS_HOST", "localhost")
REDIS_PORT = int(os.getenv("REDIS_PORT", "6379"))
VISITS_KEY = "visits"

app = FastAPI(title=APP_NAME, version=APP_VERSION)

# The client connects lazily, so the app starts even if Redis is not up yet.
redis_client = redis.Redis(
    host=REDIS_HOST,
    port=REDIS_PORT,
    socket_connect_timeout=1,
    socket_timeout=1,
    decode_responses=True,
)


@app.get("/health")
def health() -> dict:
    """Liveness/readiness endpoint. Does not depend on Redis."""
    return {"status": "ok"}


@app.get("/")
def index() -> dict:
    """Increment and return the visit counter. Degrades gracefully without Redis."""
    try:
        visits = redis_client.incr(VISITS_KEY)
        redis_status = "connected"
    except redis.exceptions.RedisError:
        visits = None
        redis_status = "unavailable"

    return {
        "app": APP_NAME,
        "version": APP_VERSION,
        "hostname": socket.gethostname(),
        "visits": visits,
        "redis": redis_status,
    }
