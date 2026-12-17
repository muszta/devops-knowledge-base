# Docker Images and Dockerfiles

A **Docker image** is a read-only, layered template containing an application and everything it needs to run — code, runtime, libraries, and config. Images are built from a **Dockerfile**, a text file of instructions. Understanding **layers, build caching, multi-stage builds, registries, and tagging** is key to producing images that are small, fast to build, and secure.

---

## Images, Containers & Layers

| Term | Meaning |
|---|---|
| **Image** | Immutable, read-only template (like a class) |
| **Container** | Running instance of an image with a writable layer (like an object) |
| **Layer** | Filesystem diff created by a Dockerfile instruction |
| **Digest** | Content-addressable SHA256 hash uniquely identifying an image (`sha256:abc...`) |
| **Tag** | Human-friendly, **mutable** label (`nginx:1.27`) |

```
┌──────────────────────────────┐
│ Container writable layer     │  ← created at docker run
├──────────────────────────────┤
│ CMD ["node","server.js"]     │  (metadata, 0 B)
│ COPY . .                     │  layer
│ RUN npm ci                   │  layer
│ COPY package*.json ./        │  layer
│ FROM node:22-alpine          │  base layers
└──────────────────────────────┘
```

- Only `RUN`, `COPY`, and `ADD` create filesystem layers; others add **metadata**
- Layers are **shared** between images that use the same base → less disk and faster pulls
- Deleting a file in a later layer does **not** shrink the image — it's still in the earlier layer

```bash
docker image ls
docker history myapp:1.0      # see layers and sizes
docker image inspect myapp:1.0
```

---

## Dockerfile Instructions

| Instruction | Purpose | Example |
|---|---|---|
| `FROM` | Base image (starts a build stage) | `FROM python:3.13-slim` |
| `WORKDIR` | Set working directory (creates it) | `WORKDIR /app` |
| `COPY` | Copy files from build context | `COPY requirements.txt .` |
| `ADD` | Like COPY + URL download / tar extraction | `ADD app.tar.gz /opt/` |
| `RUN` | Execute command at **build** time | `RUN apt-get update && apt-get install -y curl` |
| `ENV` | Environment variable (build + runtime) | `ENV PORT=8080` |
| `ARG` | Build-time variable only | `ARG VERSION=1.0` |
| `EXPOSE` | Document listening port (doesn't publish) | `EXPOSE 8080` |
| `USER` | Set user for subsequent instructions/runtime | `USER appuser` |
| `CMD` | Default command (overridable) | `CMD ["python", "app.py"]` |
| `ENTRYPOINT` | Fixed executable | `ENTRYPOINT ["/entrypoint.sh"]` |
| `HEALTHCHECK` | Container health probe | `HEALTHCHECK CMD curl -f http://localhost:8080/health` |
| `LABEL` | Metadata | `LABEL org.opencontainers.image.source=...` |
| `VOLUME` | Declare mount point | `VOLUME /data` |

### CMD vs ENTRYPOINT

| | `CMD` | `ENTRYPOINT` |
|---|---|---|
| Purpose | Default command/args | Main executable |
| Override | `docker run img other-cmd` | `docker run --entrypoint ...` |
| Combined | Provides default **args** to ENTRYPOINT | Receives CMD as args |

```dockerfile
ENTRYPOINT ["curl"]
CMD ["--help"]
# docker run img            → curl --help
# docker run img -I x.com   → curl -I x.com
```

> 💡 Use the **exec form** (`["executable", "arg"]`) rather than shell form (`executable arg`). Exec form makes your process **PID 1** so it receives signals like SIGTERM for graceful shutdown.

### COPY vs ADD
> ⚠️ Prefer `COPY`. `ADD` auto-extracts archives and can fetch URLs, which is less transparent. Use `ADD` only when you need tar extraction.

---

## A Basic Dockerfile

```dockerfile
FROM python:3.13-slim

WORKDIR /app

# Install dependencies first (cached unless requirements change)
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Then copy source code (changes often)
COPY . .

RUN useradd --create-home appuser
USER appuser

EXPOSE 8000
CMD ["gunicorn", "--bind", "0.0.0.0:8000", "app:app"]
```

```bash
docker build -t myapp:1.0 .
docker run -d -p 8000:8000 --name myapp myapp:1.0
```

---

## Build Cache

Docker caches each layer. If an instruction and its inputs haven't changed, the cached layer is reused. **Once one layer changes, every layer after it is rebuilt.**

### Cache-Friendly Ordering
```
Least frequently changed  ─────────────▶  Most frequently changed
FROM → system packages → dependency manifest → install deps → source code
```

```dockerfile
# ❌ Bad — any code change reinstalls all dependencies
COPY . .
RUN npm ci

# ✅ Good — deps cached until package files change
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
```

### Combine Commands in One RUN
```dockerfile
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
```
> ⚠️ Never put `apt-get update` in its own `RUN` — the cached layer goes stale and later installs may fail or get old packages.

### BuildKit Cache Mounts
**BuildKit** is the default builder (Docker 23+). Cache mounts persist package caches between builds without bloating the image:
```dockerfile
# syntax=docker/dockerfile:1
RUN --mount=type=cache,target=/root/.cache/pip \
    pip install -r requirements.txt
```

```bash
docker build --no-cache -t myapp .     # force a full rebuild
docker buildx build --cache-to type=registry,ref=myrepo/cache \
                    --cache-from type=registry,ref=myrepo/cache .   # CI cache
```

---

## Multi-Stage Builds

Use one stage to **build** (with compilers, SDKs) and a later stage to **run** (only the artifact). The final image contains only what's copied into the last stage.

```dockerfile
# syntax=docker/dockerfile:1

# ---- Build stage ----
FROM golang:1.23 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o /out/server ./cmd/server

# ---- Runtime stage ----
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/server /server
USER nonroot:nonroot
EXPOSE 8080
ENTRYPOINT ["/server"]
```

| Approach | Typical Go image size |
|---|---|
| Single stage (`golang:1.23`) | ~850 MB |
| Multi-stage → `distroless/static` | ~10–20 MB |

```dockerfile
# Node.js example
FROM node:22-alpine AS deps
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev

FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY --from=deps /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
USER node
CMD ["node", "dist/server.js"]
```

```bash
docker build --target build -t myapp:build .   # build only up to a stage
```

---

## Registries

A **registry** stores and distributes images.

| Registry | Notes |
|---|---|
| **Docker Hub** | Default public registry; pull rate limits for anonymous/free users |
| **Amazon ECR** | AWS-native, IAM auth, image scanning |
| **GitHub Container Registry (ghcr.io)** | Integrated with GitHub Actions |
| **Google Artifact Registry** | GCP (replaced Container Registry) |
| **Azure Container Registry** | Azure |
| **Harbor** | Self-hosted, open source (CNCF) |

### Image Naming
```
registry/namespace/repository:tag@digest
ghcr.io/myorg/api:1.4.2
123456789012.dkr.ecr.eu-central-1.amazonaws.com/api:1.4.2
nginx:1.27   →  docker.io/library/nginx:1.27
```

```bash
docker login ghcr.io
docker tag myapp:1.0 ghcr.io/myorg/myapp:1.0
docker push ghcr.io/myorg/myapp:1.0
docker pull ghcr.io/myorg/myapp:1.0

# ECR login
aws ecr get-login-password --region eu-central-1 \
  | docker login --username AWS --password-stdin 123456789012.dkr.ecr.eu-central-1.amazonaws.com
```

---

## Tagging Strategies

| Tag Style | Example | Pros / Cons |
|---|---|---|
| `latest` | `myapp:latest` | ⚠️ Mutable, ambiguous — avoid in production |
| SemVer | `myapp:1.4.2`, `1.4`, `1` | Clear versioning for releases |
| Git SHA | `myapp:3f9a2c1` | Exact traceability to source |
| Build/date | `myapp:2026.12.17-42` | Ordered, traceable |
| Digest pin | `myapp@sha256:...` | **Immutable** — guaranteed identical image |

> 💡 Common CI practice: tag every build with the **Git SHA**, and also with **SemVer** on releases. Enable **tag immutability** in ECR/registries so a tag can't be overwritten.

### Multi-Architecture Images
```bash
docker buildx build --platform linux/amd64,linux/arm64 \
  -t ghcr.io/myorg/myapp:1.0 --push .
```
Needed for ARM hosts like **AWS Graviton** and Apple Silicon Macs.

---

## Key Exam/Interview Points

- Images are **immutable and layered**; containers add a **writable layer**
- `RUN`, `COPY`, `ADD` create layers; deleting files later doesn't shrink earlier layers
- **Order instructions from least to most frequently changing** to maximize cache hits
- A changed layer **invalidates all subsequent layers**
- **CMD** = overridable defaults; **ENTRYPOINT** = fixed executable; CMD becomes args to ENTRYPOINT
- Use **exec form** so the app is PID 1 and receives SIGTERM
- Prefer **COPY** over **ADD**
- **Multi-stage builds** drastically reduce image size by leaving build tools behind
- `ARG` is build-time only; `ENV` persists into the running container
- `EXPOSE` only documents — use `-p` to publish ports
- Avoid `latest` in production; use **SemVer / Git SHA** tags or pin by **digest**
- `docker buildx` builds **multi-arch** images (amd64 + arm64)

---

*Last updated: December 2026*
