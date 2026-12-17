# Docker Compose

**Docker Compose** is a tool for defining and running **multi-container applications** with a single YAML file. Instead of typing long `docker run` commands, you declare **services, networks, volumes, environment variables, and healthchecks** in a `compose.yaml` file and manage the whole stack with `docker compose up`. It's ideal for **local development, testing, CI, and small single-host deployments**.

---

## Compose V2

| | Compose V1 (legacy) | Compose V2 (current) |
|---|---|---|
| Command | `docker-compose` (Python) | `docker compose` (Go, Docker CLI plugin) |
| Status | End-of-life since 2023 | Default, bundled with Docker |
| File name | `docker-compose.yml` | `compose.yaml` (preferred; old names still work) |
| `version:` key | Required | **Obsolete** — ignored with a warning |

> 💡 Follows the open **Compose Specification**. Drop the `version: "3.8"` line from old files.

---

## compose.yaml Structure

```yaml
name: myapp                 # project name (optional)

services:                   # containers to run
  web: ...
  db: ...

networks:                   # custom networks (optional)
  backend: ...

volumes:                    # named volumes (optional)
  db-data: ...

configs: ...                # config files (optional)
secrets: ...                # secrets (optional)
```

---

## A Complete Example

```yaml
name: shop

services:
  web:
    build:
      context: ./web
      dockerfile: Dockerfile
      target: runtime
    image: ghcr.io/myorg/shop-web:dev
    ports:
      - "8080:3000"               # host:container
    environment:
      NODE_ENV: development
      DATABASE_URL: postgres://shop:${DB_PASSWORD}@db:5432/shop
      REDIS_URL: redis://cache:6379
    env_file:
      - .env
    depends_on:
      db:
        condition: service_healthy
      cache:
        condition: service_started
    networks:
      - frontend
      - backend
    restart: unless-stopped
    develop:
      watch:
        - action: sync
          path: ./web/src
          target: /app/src

  db:
    image: postgres:17-alpine
    environment:
      POSTGRES_USER: shop
      POSTGRES_DB: shop
      POSTGRES_PASSWORD_FILE: /run/secrets/db_password
    secrets:
      - db_password
    volumes:
      - db-data:/var/lib/postgresql/data
      - ./db/init.sql:/docker-entrypoint-initdb.d/init.sql:ro
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U shop -d shop"]
      interval: 10s
      timeout: 5s
      retries: 5
      start_period: 20s
    networks:
      - backend

  cache:
    image: redis:7-alpine
    networks:
      - backend

networks:
  frontend:
  backend:
    internal: true                # no external access

volumes:
  db-data:

secrets:
  db_password:
    file: ./secrets/db_password.txt
```

---

## Services

| Key | Purpose |
|---|---|
| `image` | Image to run (pulled if missing) |
| `build` | Build from a Dockerfile (`context`, `dockerfile`, `target`, `args`) |
| `ports` | Publish ports `"HOST:CONTAINER"` |
| `expose` | Expose port to other services only (not host) |
| `command` | Override image `CMD` |
| `entrypoint` | Override image `ENTRYPOINT` |
| `environment` / `env_file` | Environment variables |
| `volumes` | Mounts (named volumes, bind mounts) |
| `networks` | Networks to join |
| `depends_on` | Startup order / conditions |
| `healthcheck` | Health probe |
| `restart` | `no`, `always`, `on-failure`, `unless-stopped` |
| `deploy.resources` | CPU/memory limits |
| `profiles` | Only start service when profile is active |
| `user` | Run as a specific UID:GID |

```yaml
services:
  worker:
    image: myapp-worker
    deploy:
      replicas: 2
      resources:
        limits:
          cpus: "0.50"
          memory: 512M
    profiles: ["workers"]     # docker compose --profile workers up
```

> ⚠️ Quote port mappings (`"8080:80"`). Unquoted values like `22:22` can be parsed by YAML as base-60 numbers.

---

## Networking

- Compose creates a **default network** for the project (`<project>_default`)
- Services reach each other by **service name** as DNS hostname (`db`, `cache`)
- Use the **container port**, not the published host port, for service-to-service traffic

```
web  ──▶  postgres://db:5432        ✅ (service name + container port)
web  ──▶  postgres://localhost:5432 ❌ (localhost = the web container itself)
```

| Option | Effect |
|---|---|
| Custom networks | Segment services (frontend vs backend) |
| `internal: true` | Network has no outbound internet access |
| `aliases` | Extra DNS names for a service on a network |
| `external: true` | Use a pre-existing network not managed by this project |

---

## Volumes

| Type | Syntax | Use Case |
|---|---|---|
| **Named volume** | `db-data:/var/lib/postgresql/data` | Persistent data managed by Docker |
| **Bind mount** | `./src:/app/src` | Live code editing in development |
| **Read-only** | `./config.yml:/app/config.yml:ro` | Config files |
| **tmpfs** | `tmpfs: /tmp` | In-memory, ephemeral |

> ⚠️ `docker compose down -v` **deletes named volumes** — including your database data.

---

## Environment Variables

### Precedence (highest → lowest)
1. `docker compose run -e VAR=x`
2. `environment:` in compose.yaml
3. `env_file:` entries
4. `ENV` in the Dockerfile

### Interpolation
Compose substitutes `${VAR}` in the YAML from the shell environment or a `.env` file in the project directory:

```yaml
services:
  api:
    image: "myapp:${TAG:-latest}"        # default if unset
    environment:
      API_KEY: ${API_KEY:?API_KEY is required}   # error if unset
```

```bash
# .env (auto-loaded for interpolation)
TAG=1.4.2
DB_PASSWORD=devpassword
```

> 💡 The project-level `.env` is used for **interpolating the YAML**; `env_file:` passes variables **into the container**. They're different things.

> ⚠️ Add `.env` to `.gitignore`. Commit a `.env.example` with placeholder values instead.

---

## Healthchecks & depends_on

`depends_on` controls **startup order**. By default it only waits for the container to **start**, not to be **ready**.

| Condition | Waits until |
|---|---|
| `service_started` | Container started (default) |
| `service_healthy` | Healthcheck reports healthy |
| `service_completed_successfully` | Container exited with code 0 (e.g., migrations) |

```yaml
services:
  migrate:
    image: myapp
    command: ["npm", "run", "migrate"]
    depends_on:
      db:
        condition: service_healthy
  api:
    image: myapp
    depends_on:
      migrate:
        condition: service_completed_successfully
```

> 💡 Apps should still **retry connections** — dependencies can restart at any time after startup.

---

## Common Commands

```bash
docker compose up -d                 # create & start in background
docker compose up -d --build         # rebuild images first
docker compose watch                 # sync code changes live (develop.watch)
docker compose ps                    # list services
docker compose logs -f web           # follow logs of a service
docker compose exec web sh           # shell into running service
docker compose run --rm web npm test # one-off command in new container
docker compose stop                  # stop without removing
docker compose down                  # stop & remove containers + networks
docker compose down -v               # ...and named volumes
docker compose pull                  # pull latest images
docker compose config                # validate & print merged config
docker compose up -d --scale worker=3
```

### Multiple Files / Overrides
```bash
# compose.override.yaml is merged automatically if present
docker compose -f compose.yaml -f compose.prod.yaml up -d
```

```yaml
# compose.yaml can also include other files
include:
  - ./monitoring/compose.yaml
```

---

## Compose vs Kubernetes

| | Docker Compose | Kubernetes |
|---|---|---|
| Scope | Single host | Cluster of many nodes |
| Complexity | Low | High |
| Self-healing / autoscaling | Restart policies only | Full (ReplicaSets, HPA) |
| Best for | Local dev, CI, small apps | Production at scale |

> 💡 Tools like **Kompose** convert Compose files to Kubernetes manifests as a starting point.

---

## Key Exam/Interview Points

- Use **`docker compose`** (V2); the `version:` key is obsolete; preferred filename is **`compose.yaml`**
- Services discover each other by **service name** via Compose's built-in DNS
- Use **container ports** between services; `ports:` publishes to the host
- `depends_on` alone only orders startup — use **`condition: service_healthy`** with a healthcheck
- `service_completed_successfully` is useful for **migration/init** containers
- **Named volumes** persist data; **bind mounts** are for live code in dev
- `docker compose down -v` **deletes volumes**
- `.env` file is for **YAML interpolation**; `env_file:` injects vars into containers
- `compose.override.yaml` is **auto-merged**; use `-f` for environment-specific files
- Compose is **single-host**; use Kubernetes/ECS for multi-node production

---

*Last updated: December 2026*
