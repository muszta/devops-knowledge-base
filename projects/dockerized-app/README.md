# Project: Dockerized Application

A tiny **Python (FastAPI)** web app with a **Redis-backed visit counter**, packaged with a multi-stage, non-root Dockerfile and run locally with Docker Compose. The same image is built by the [GitHub Actions pipeline](../github-actions-pipeline/) and deployed by the [Kubernetes project](../kubernetes-microservices/).

---

## Goal

- Containerize a real (if small) application following Docker best practices
- Use a **multi-stage build** to keep the runtime image small
- Run as a **non-root user** with a fixed UID (so Kubernetes can enforce it)
- Wire up two containers (app + Redis) with **Docker Compose**, health checks and a named volume
- Have tests and linting ready for CI

---

## Architecture

```mermaid
flowchart LR
    user([Browser / curl]) -->|"HTTP :8000"| app

    subgraph compose["Docker Compose project: devops-demo"]
        app["app<br/>FastAPI + Uvicorn<br/>UID 10001"]
        redis[("redis:7-alpine<br/>visit counter")]
        vol[(volume: redis-data)]
        app -->|"INCR visits<br/>redis:6379"| redis
        redis --- vol
    end
```

### Endpoints

| Method | Path | Description |
|---|---|---|
| `GET` | `/health` | Returns `{"status": "ok"}` — used by Docker/Kubernetes health checks (does **not** depend on Redis) |
| `GET` | `/` | Increments the visit counter in Redis and returns app name, version, hostname and visit count |
| `GET` | `/docs` | Auto-generated Swagger UI (FastAPI built-in) |

If Redis is down, `/` still returns `200` with `"visits": null` and `"redis": "unavailable"` — the app degrades instead of crashing.

### Configuration (environment variables)

| Variable | Default | Description |
|---|---|---|
| `APP_NAME` | `devops-demo-app` | Name shown in responses |
| `APP_VERSION` | `1.0.0` | Version shown in responses (also set as a build arg) |
| `REDIS_HOST` | `localhost` | Redis hostname (`redis` in Compose and Kubernetes) |
| `REDIS_PORT` | `6379` | Redis port |

### Files

```
dockerized-app/
├── app/
│   ├── __init__.py
│   └── main.py            # FastAPI app
├── tests/
│   └── test_main.py       # pytest tests (Redis is faked, no server needed)
├── requirements.txt       # runtime dependencies (pinned)
├── requirements-dev.txt   # + pytest, httpx, ruff
├── pyproject.toml         # pytest + ruff config
├── Dockerfile             # multi-stage, non-root
├── .dockerignore
└── compose.yaml           # app + redis
```

---

## Prerequisites

- [Docker Desktop](https://docs.docker.com/get-docker/) (or Docker Engine + Compose v2)
- Optional, for running without Docker: Python 3.12+

---

## How to Run

### Option 1: Docker Compose (recommended)

```bash
cd projects/dockerized-app

docker compose up --build -d
docker compose ps            # both services should be "healthy" / "running"

curl http://localhost:8000/health
curl http://localhost:8000/          # run a few times, "visits" increases
docker compose logs -f app
```

Restart the stack and the counter survives — it is stored in the `redis-data` volume (Redis runs with `--appendonly yes`).

### Option 2: Plain Docker

```bash
docker build -t devops-demo-app:1.0.0 .
docker image ls devops-demo-app             # check the image size

docker network create demo-net
docker run -d --name redis --network demo-net redis:7-alpine
docker run -d --name app --network demo-net -p 8000:8000 \
  -e REDIS_HOST=redis devops-demo-app:1.0.0

docker exec app id     # uid=10001(app) gid=10001(app) - not root
```

### Option 3: Locally with Python (for development)

```bash
python -m venv .venv
source .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements-dev.txt

uvicorn app.main:app --reload    # Redis optional: without it, visits = null
```

### Lint and Test

```bash
ruff check .
ruff format --check .
pytest -v
```

The tests replace the Redis client with a small fake, so no Redis server is needed — exactly what CI runs.

---

## How to Clean Up

```bash
# Compose: stop containers, remove network and the redis-data volume
docker compose down -v

# Plain Docker (Option 2)
docker rm -f app redis
docker network rm demo-net

# Remove the image
docker image rm devops-demo-app:1.0.0
```

---

## What I Learned

- **Multi-stage builds**: dependencies are installed into a virtualenv in a `builder` stage, and only `/opt/venv` + the app code are copied into the final image — no pip cache, no build leftovers
- **Layer caching**: copying `requirements.txt` before the source code means code changes don't reinstall dependencies
- **Non-root with a numeric UID** (`USER 10001:10001`) — Kubernetes `runAsNonRoot` can only verify numeric UIDs
- `.dockerignore` keeps the build context small and stops `.git`, `.env` and tests from ending up in the image
- `depends_on` with `condition: service_healthy` waits for Redis to actually answer `PING`, not just for the container to start
- Services in the same Compose project resolve each other by **service name** (`REDIS_HOST=redis`)
- A health endpoint should not depend on downstream services, or one Redis hiccup restarts every app container

## Possible Improvements

- Pin base images by digest (`python:3.12-slim@sha256:...`) for fully reproducible builds
- Try a distroless or Chainguard base image to shrink the attack surface further
- Scan the image with `trivy image devops-demo-app:1.0.0`
- Add a separate `/ready` endpoint that does check Redis (readiness vs liveness)
- Add Redis authentication and pass the password via a secret
- Expose Prometheus metrics (`/metrics`) and structured JSON logging

---

*Last updated: December 2026*
