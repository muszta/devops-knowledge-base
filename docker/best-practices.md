# Docker Best Practices

Building a container that "works" is easy; building one that is **small, secure, fast to build, and production-ready** takes discipline. This guide covers the key practices: **minimal base images**, running as **non-root**, using **.dockerignore**, handling **secrets** safely, **image scanning**, **version pinning**, **one process per container**, and proper **logging**.

---

## Quick Checklist

| ✅ Practice | Why |
|---|---|
| Use small, official/verified base images | Smaller attack surface, faster pulls |
| Use multi-stage builds | Leave compilers and build tools out of the final image |
| Pin versions (tags or digests) | Reproducible builds |
| Run as a non-root user | Limit damage if compromised |
| Add a `.dockerignore` | Smaller context, no leaked secrets |
| Never bake secrets into images | Layers are readable by anyone with the image |
| Scan images for vulnerabilities | Catch CVEs before production |
| One concern per container | Easier scaling, logging, and restarts |
| Log to stdout/stderr | Let the platform collect logs |
| Add healthchecks and handle SIGTERM | Reliable orchestration and graceful shutdown |

---

## Small Base Images

| Base Image | Approx. Size | Notes |
|---|---|---|
| `ubuntu:24.04` | ~78 MB | Full distro, familiar tooling |
| `debian:12-slim` | ~75 MB | Minimal Debian |
| `python:3.13` | ~1 GB | Includes build tools — use for build stages only |
| `python:3.13-slim` | ~130 MB | Good default for Python |
| `alpine:3.21` | ~8 MB | Tiny; uses **musl** libc |
| `gcr.io/distroless/static` | ~2 MB | No shell, no package manager |
| Chainguard / Docker Hardened Images | Very small | Minimal, frequently rebuilt, low/zero known CVEs |
| `scratch` | 0 MB | Empty — for static binaries only |

> ⚠️ **Alpine's musl libc** can cause compatibility or performance issues with some Python wheels, Node native modules, and DNS behavior. `-slim` (glibc) images are often the safer default.

> 💡 **Distroless** images have no shell — great for security, but debugging needs `kubectl debug` / `docker debug` or a `:debug` variant.

---

## Run as Non-Root

By default, containers run as **root** (UID 0). If an attacker escapes the app, root makes container breakout and host compromise much easier.

```dockerfile
# Debian/Ubuntu-based
RUN groupadd --system app && useradd --system --gid app --no-create-home app
USER app

# Alpine
RUN addgroup -S app && adduser -S app -G app
USER app

# Many official images ship a user already
FROM node:22-alpine
USER node
```

Set file ownership during copy:
```dockerfile
COPY --chown=app:app . /app
```

### Extra Runtime Hardening
```bash
docker run \
  --user 10001:10001 \
  --read-only \
  --tmpfs /tmp \
  --cap-drop ALL \
  --security-opt no-new-privileges \
  myapp:1.0
```

> 💡 Non-root users can't bind ports below 1024 by default — have your app listen on **8080** and map it (`-p 80:8080`).

---

## .dockerignore

The **build context** (everything in the build directory) is sent to the builder. A `.dockerignore` excludes files from it.

```gitignore
# .dockerignore
.git
.gitignore
node_modules
**/__pycache__
*.log
dist
coverage
.env
.env.*
*.pem
.aws
.vscode
.idea
Dockerfile*
compose*.yaml
README.md
```

Benefits:
- **Faster builds** (smaller context)
- **Better caching** (irrelevant changes don't bust `COPY . .`)
- **Prevents leaking** `.env`, keys, and `.git` history into the image

---

## Secrets Management

> ⚠️ **Never** put secrets in `ENV`, `ARG`, or copied files. They persist in image layers and metadata — anyone who pulls the image can read them with `docker history` or by extracting layers.

```dockerfile
# ❌ Bad
ENV DB_PASSWORD=supersecret
ARG NPM_TOKEN
COPY .npmrc .
```

### Build-Time Secrets (BuildKit)
```dockerfile
# syntax=docker/dockerfile:1
RUN --mount=type=secret,id=npm_token \
    NPM_TOKEN=$(cat /run/secrets/npm_token) npm ci
```
```bash
docker build --secret id=npm_token,env=NPM_TOKEN -t myapp .
```
The secret is available **only during that RUN step** and never written to a layer.

### Runtime Secrets
| Platform | Mechanism |
|---|---|
| Docker Compose / Swarm | `secrets:` mounted at `/run/secrets/<name>` |
| Kubernetes | Secrets (ideally via External Secrets Operator / CSI driver) |
| AWS ECS | Secrets Manager / SSM Parameter Store references |
| General | HashiCorp Vault, cloud secret managers |

> 💡 Prefer **files** over environment variables for secrets — env vars can leak via `docker inspect`, crash dumps, and child processes.

---

## Image Scanning & Supply Chain Security

```bash
# Trivy (open source, very popular)
trivy image --severity HIGH,CRITICAL myapp:1.0

# Docker Scout
docker scout cves myapp:1.0
docker scout recommendations myapp:1.0

# Grype
grype myapp:1.0
```

| Practice | Tool Examples |
|---|---|
| Vulnerability scanning in CI | Trivy, Grype, Docker Scout, Snyk |
| Registry scanning | ECR enhanced scanning (Inspector), Harbor, GHCR |
| SBOM generation | `syft`, `docker buildx build --sbom=true` |
| Image signing & verification | Sigstore **cosign**, Notation |
| Build provenance | `--provenance=true`, SLSA attestations |
| Dockerfile linting | **hadolint**, `docker build --check` |

```yaml
# GitHub Actions example — fail on critical CVEs
- name: Scan image
  uses: aquasecurity/trivy-action@master
  with:
    image-ref: ghcr.io/myorg/myapp:${{ github.sha }}
    severity: CRITICAL,HIGH
    exit-code: "1"
```

> ⚠️ Pin third-party GitHub Actions to a **full commit SHA** in production pipelines — tags like `@master` can be moved by the upstream author.

> 💡 Rebuild images regularly (e.g., weekly) even without code changes, to pick up base image security patches.

---

## Pinning Versions

```dockerfile
# ❌ Unpredictable
FROM node:latest
RUN apt-get install -y curl

# ✅ Pinned tag
FROM node:22.12-alpine3.21

# ✅✅ Pinned by digest (immutable)
FROM node:22.12-alpine3.21@sha256:<digest>
```

- Pin **base images**, **OS packages** (where practical), and **app dependencies** (lockfiles: `package-lock.json`, `poetry.lock`, `go.sum`)
- Use `npm ci` / `pip install -r requirements.txt` with pinned versions, not floating ranges
- Automate updates with **Dependabot** or **Renovate** so pinning doesn't mean stagnating

---

## One Process per Container

- Each container should have **one concern** (web server, worker, database)
- Scale, update, and restart components independently
- Clean logs and health signals per service
- Use Compose / Kubernetes to run related containers together (or sidecars in a pod)

### PID 1 and Signal Handling
The main process runs as **PID 1**, which has special signal behavior and must reap zombie processes.

```dockerfile
# ✅ Exec form — app receives SIGTERM directly
CMD ["node", "server.js"]

# ❌ Shell form — /bin/sh is PID 1 and may not forward SIGTERM
CMD node server.js
```

```bash
docker run --init myapp    # adds tini as PID 1 to forward signals & reap zombies
```

> ⚠️ If the app ignores SIGTERM, `docker stop` waits 10 seconds then sends **SIGKILL** — no graceful shutdown, dropped requests.

---

## Logging

- Write logs to **stdout/stderr**, not files inside the container
- Let the runtime / platform ship logs (Fluent Bit, CloudWatch, Loki, Datadog)
- Use **structured (JSON) logs** for easier querying

```dockerfile
# Official nginx image trick: symlink log files to stdout/stderr
RUN ln -sf /dev/stdout /var/log/nginx/access.log \
 && ln -sf /dev/stderr /var/log/nginx/error.log
```

### Configure Log Rotation
The default `json-file` driver can fill the disk if unbounded:
```json
// /etc/docker/daemon.json
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
```

| Log Driver | Destination |
|---|---|
| `json-file` | Local JSON files (default) |
| `local` | Optimized local storage with rotation |
| `journald` | systemd journal |
| `awslogs` | Amazon CloudWatch Logs |
| `fluentd` | Fluentd / Fluent Bit collector |

---

## Other Production Tips

- Add a **`HEALTHCHECK`** (or Kubernetes liveness/readiness probes)
- Set **memory and CPU limits** to prevent noisy neighbors
- Treat containers as **immutable and ephemeral** — store state in volumes or external services
- Configure via **environment variables** (12-factor app)
- Add **OCI labels** (`org.opencontainers.image.source`, `version`, `revision`) for traceability
- Clean package caches in the **same `RUN`** layer they were created in

```dockerfile
HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD wget -qO- http://localhost:8080/health || exit 1
```

---

## Key Exam/Interview Points

- Use **minimal base images** (slim, distroless, Alpine, hardened images) and **multi-stage builds**
- Containers run as **root by default** — always set a non-root `USER`
- `.dockerignore` speeds up builds and prevents leaking `.env`, keys, and `.git`
- **Secrets in ENV/ARG/COPY persist in image layers** — use BuildKit `--mount=type=secret` and runtime secret stores
- **Scan images** (Trivy, Docker Scout, Grype) in CI and fail on critical CVEs; generate **SBOMs** and **sign** images (cosign)
- **Pin** base images by tag or **digest**; use lockfiles; automate updates with Dependabot/Renovate
- **One process/concern per container**
- Use **exec-form CMD** so the app is PID 1 and handles **SIGTERM**; `--init` adds tini
- `docker stop` sends SIGTERM, then **SIGKILL after 10s**
- Log to **stdout/stderr** and configure **log rotation** to avoid filling disks
- Lint Dockerfiles with **hadolint**

---

*Last updated: December 2026*
