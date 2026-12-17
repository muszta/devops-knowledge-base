# GitLab CI/CD

**GitLab CI/CD** is the CI/CD engine built into GitLab. Pipelines are defined in a single **`.gitlab-ci.yml`** file at the root of the repository and executed by **GitLab Runners**. GitLab bundles source control, CI/CD, container registry, package registry, security scanning, and environments in one platform — a strong fit for teams wanting an **all-in-one DevSecOps** toolchain, including self-managed installs.

---

## Core Concepts

| Concept | Description |
|---|---|
| **Pipeline** | Top-level run triggered by a push, MR, schedule, tag, API call, etc. |
| **Stage** | Group of jobs; stages run **sequentially**, jobs inside a stage run **in parallel** |
| **Job** | Script executed by a runner; the basic unit of work |
| **Runner** | Agent (GitLab Runner) that picks up and executes jobs |
| **Executor** | How the runner runs the job: Docker, Kubernetes, Shell, etc. |
| **Artifact** | Files passed to later jobs / downloadable from the UI |
| **Cache** | Files reused between pipelines to speed things up |
| **Environment** | Deployment target tracked by GitLab (staging, production) |

```
Pipeline
 ├── stage: build   → [build-app]
 ├── stage: test    → [unit-tests] [lint] [sast]      (parallel)
 ├── stage: package → [docker-build]
 └── stage: deploy  → [deploy-staging] → [deploy-prod (manual)]
```

> 💡 Use **`needs:`** to build a **DAG** — a job starts as soon as its dependencies finish, instead of waiting for the whole previous stage.

---

## `.gitlab-ci.yml` Structure

```yaml
stages:            # order of stages (defaults: .pre, build, test, deploy, .post)
  - build
  - test
  - deploy

default:           # defaults applied to every job
  image: node:22-alpine
  interruptible: true
  retry: 1

variables:         # global variables
  NODE_ENV: test

build-app:
  stage: build
  script:
    - npm ci
    - npm run build
  artifacts:
    paths: [dist/]
    expire_in: 1 week

unit-tests:
  stage: test
  script:
    - npm ci
    - npm test
```

### Common Job Keywords
| Keyword | Purpose |
|---|---|
| `stage` | Which stage the job belongs to |
| `image` / `services` | Docker image for the job / sidecar containers (e.g. `postgres:17`) |
| `script` / `before_script` / `after_script` | Commands to run |
| `rules` | When to add the job to a pipeline |
| `needs` | Job dependencies (DAG) and which artifacts to fetch |
| `artifacts` / `cache` | Persist outputs / reuse dependencies |
| `environment` | Deployment target |
| `when` | `on_success` (default), `manual`, `always`, `on_failure`, `delayed`, `never` |
| `allow_failure` | Don't fail the pipeline if this job fails |
| `tags` | Select specific runners |
| `parallel` / `parallel:matrix` | Run N copies or a matrix of the job |
| `timeout`, `retry`, `interruptible` | Execution control |
| `extends` / YAML anchors / `!reference` | Reuse configuration |

---

## Runners

| Runner type | Scope |
|---|---|
| **Instance runners** (formerly "shared") | Available to all projects (GitLab.com provides hosted Linux, Windows, macOS, GPU runners) |
| **Group runners** | All projects in a group |
| **Project runners** | One (or a few) projects |

| Executor | Notes |
|---|---|
| **Docker** | Each job in a clean container — most common |
| **Kubernetes** | Each job as a pod — scales well on clusters |
| **Shell** | Runs directly on the host — simple but no isolation |
| **Docker Autoscaler / Instance** | Autoscale VMs on AWS/GCP/Azure (replaces Docker Machine) |

```bash
# Register a runner (token created in UI: Settings → CI/CD → Runners)
gitlab-runner register \
  --url https://gitlab.com \
  --token glrt-XXXXXXXX \
  --executor docker \
  --docker-image alpine:latest
```

> ⚠️ The legacy **registration token** flow is deprecated — use **runner authentication tokens** (`glrt-`) created in the UI/API.

---

## Rules: Controlling When Jobs Run

`rules` are evaluated in order; the first match decides. (Replaces the legacy `only`/`except`.)

```yaml
deploy-prod:
  stage: deploy
  script: ./deploy.sh production
  rules:
    - if: $CI_COMMIT_TAG =~ /^v\d+\.\d+\.\d+$/
      when: manual
    - when: never

lint:
  script: npm run lint
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
    - changes:
        - src/**/*
```

### Workflow Rules (Whole Pipeline)
```yaml
workflow:
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH && $CI_OPEN_MERGE_REQUESTS
      when: never                 # avoid duplicate branch + MR pipelines
    - if: $CI_COMMIT_BRANCH
    - if: $CI_COMMIT_TAG
```

| Rule clause | Meaning |
|---|---|
| `if:` | Variable expression |
| `changes:` | Files changed match a pattern |
| `exists:` | File exists in the repo |
| `when:` | Outcome (`manual`, `never`, `delayed`, ...) |
| `variables:` | Set variables when the rule matches |

---

## Variables

| Source | Example |
|---|---|
| **Predefined** | `CI_COMMIT_SHA`, `CI_COMMIT_SHORT_SHA`, `CI_COMMIT_REF_NAME`, `CI_DEFAULT_BRANCH`, `CI_REGISTRY_IMAGE`, `CI_PIPELINE_SOURCE` |
| **`.gitlab-ci.yml`** | Global or job-level `variables:` (non-secret only) |
| **Project / Group / Instance settings** | Settings → CI/CD → Variables (secrets go here) |
| **Pipeline run / schedule / API** | Override at trigger time |

Variable options in the UI:
- **Protected** — only exposed to pipelines on protected branches/tags
- **Masked** (or **masked and hidden**) — redacted from job logs
- **Environment scope** — e.g. only for `production`
- **File type** — value written to a temp file; variable holds the path (great for kubeconfigs, certs)

> 💡 For cloud access, prefer **ID tokens (OIDC)** — `id_tokens:` in the job — and exchange them for short-lived AWS/GCP/Vault credentials instead of storing static keys. GitLab also integrates natively with **HashiCorp Vault** and cloud secret managers via `secrets:`.

```yaml
assume-role:
  id_tokens:
    AWS_ID_TOKEN:
      aud: sts.amazonaws.com
  script:
    - >
      aws sts assume-role-with-web-identity
      --role-arn "$AWS_ROLE_ARN" --role-session-name "gitlab-$CI_JOB_ID"
      --web-identity-token "$AWS_ID_TOKEN"
```

---

## Artifacts vs Cache

| | **Artifacts** | **Cache** |
|---|---|---|
| Purpose | Pass **build outputs** between stages/jobs | Speed up jobs (dependencies) |
| Reliability | Guaranteed available to later jobs | Best effort — may be missing |
| Stored | GitLab server / object storage | Runner (local or S3/GCS distributed cache) |
| Downloadable in UI | ✅ | ❌ |
| Typical content | `dist/`, binaries, test reports | `node_modules/`, `.m2/`, `.cache/pip` |

```yaml
unit-tests:
  cache:
    key:
      files: [package-lock.json]     # new cache when lockfile changes
    paths: [.npm/]
    policy: pull-push
  script:
    - npm ci --cache .npm --prefer-offline
    - npm test
  artifacts:
    when: always
    reports:
      junit: junit.xml               # shown in MR widget
      coverage_report:
        coverage_format: cobertura
        path: coverage/cobertura-coverage.xml
    expire_in: 30 days
```

> ⚠️ Don't use cache to pass build outputs between jobs — it's not guaranteed. Use **artifacts**.

---

## Environments & Deployments

```yaml
deploy-review:
  stage: deploy
  script: ./deploy-review.sh
  environment:
    name: review/$CI_COMMIT_REF_SLUG
    url: https://$CI_COMMIT_REF_SLUG.review.example.com
    on_stop: stop-review
    auto_stop_in: 2 days
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"

stop-review:
  stage: deploy
  script: ./destroy-review.sh
  environment:
    name: review/$CI_COMMIT_REF_SLUG
    action: stop
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
      when: manual
```

- **Review apps** — dynamic environment per merge request
- **Protected environments** — restrict who can deploy; require **deployment approvals**
- **Rollback** — re-deploy a previous successful deployment from the Environments page
- `resource_group:` — ensures only **one deployment at a time** per environment

---

## Includes, Templates & Components

Split and reuse configuration:

```yaml
include:
  - local: ci/build.yml                         # same repo
  - project: my-group/ci-templates              # another project
    ref: v3.1.0
    file: /templates/docker.yml
  - remote: https://example.com/ci/common.yml   # any URL
  - template: Jobs/SAST.gitlab-ci.yml           # GitLab-provided template
  - component: $CI_SERVER_FQDN/my-group/components/trivy@1.2.0
    inputs:
      image: $CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA
```

| Mechanism | Use |
|---|---|
| `extends:` | Inherit from a hidden job (`.template`) |
| YAML anchors (`&`, `<<: *`) | Reuse within one file |
| `!reference [.job, script]` | Reuse specific sections |
| **CI/CD Components** + **CI/CD Catalog** | Versioned, reusable pipeline building blocks with typed `inputs` (recommended) |
| **Parent-child pipelines** | `trigger: include:` — split monorepo pipelines |
| **Multi-project pipelines** | `trigger: project:` — trigger downstream projects |

---

## Full Example

```yaml
# .gitlab-ci.yml
stages: [test, build, scan, deploy]

workflow:
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH && $CI_OPEN_MERGE_REQUESTS
      when: never
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
    - if: $CI_COMMIT_TAG

variables:
  IMAGE: $CI_REGISTRY_IMAGE:$CI_COMMIT_SHORT_SHA

default:
  image: node:22-alpine
  interruptible: true

.node-cache: &node-cache
  key:
    files: [package-lock.json]
  paths: [.npm/]

include:
  - template: Jobs/SAST.gitlab-ci.yml
  - template: Jobs/Secret-Detection.gitlab-ci.yml

lint:
  stage: test
  cache: *node-cache
  script:
    - npm ci --cache .npm --prefer-offline
    - npm run lint

unit-tests:
  stage: test
  cache: *node-cache
  services:
    - name: postgres:17
      alias: db
  variables:
    POSTGRES_PASSWORD: test
    DATABASE_URL: postgres://postgres:test@db:5432/postgres
  script:
    - npm ci --cache .npm --prefer-offline
    - npm test -- --coverage
  coverage: '/Lines\s*:\s*(\d+\.?\d*)%/'
  artifacts:
    when: always
    reports:
      junit: junit.xml

docker-build:
  stage: build
  image: docker:28
  services: [docker:28-dind]
  variables:
    DOCKER_TLS_CERTDIR: "/certs"
  needs: [lint, unit-tests]
  before_script:
    - echo "$CI_REGISTRY_PASSWORD" | docker login -u "$CI_REGISTRY_USER" --password-stdin "$CI_REGISTRY"
  script:
    - docker build --pull -t "$IMAGE" .
    - docker push "$IMAGE"
    - |
      if [ -n "$CI_COMMIT_TAG" ]; then
        docker tag "$IMAGE" "$CI_REGISTRY_IMAGE:$CI_COMMIT_TAG"
        docker push "$CI_REGISTRY_IMAGE:$CI_COMMIT_TAG"
      fi
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
    - if: $CI_COMMIT_TAG

container-scan:
  stage: scan
  image:
    name: aquasec/trivy:latest
    entrypoint: [""]
  needs: [docker-build]
  variables:
    TRIVY_USERNAME: $CI_REGISTRY_USER
    TRIVY_PASSWORD: $CI_REGISTRY_PASSWORD
  script:
    - trivy image --exit-code 1 --severity CRITICAL,HIGH "$IMAGE"
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH
    - if: $CI_COMMIT_TAG

.deploy: &deploy
  stage: deploy
  image: alpine/helm:3
  script:
    - helm upgrade --install my-app ./chart
        --namespace "$KUBE_NAMESPACE" --create-namespace
        --set image.repository="$CI_REGISTRY_IMAGE"
        --set image.tag="$CI_COMMIT_SHORT_SHA"
        --wait --timeout 5m

deploy-staging:
  <<: *deploy
  variables:
    KUBE_NAMESPACE: staging
  environment:
    name: staging
    url: https://staging.example.com
  resource_group: staging
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH

deploy-production:
  <<: *deploy
  variables:
    KUBE_NAMESPACE: production
  environment:
    name: production
    url: https://app.example.com
  resource_group: production
  rules:
    - if: $CI_COMMIT_TAG =~ /^v\d+\.\d+\.\d+$/
      when: manual
```

> 💡 Docker-in-Docker (`dind`) needs a **privileged** runner. Rootless alternatives: **Kaniko** (now community-maintained), **Buildah**, or **BuildKit** rootless.

---

## Key Exam/Interview Points

- Pipeline config lives in **`.gitlab-ci.yml`** at the repo root
- **Stages run sequentially**, jobs within a stage run **in parallel**; `needs:` creates a **DAG**
- **`rules`** replace `only/except`; **`workflow:rules`** control whether a pipeline is created at all
- **Artifacts** = guaranteed outputs passed between jobs; **cache** = best-effort speed-up
- Variables can be **protected** (protected branches only), **masked**, **environment-scoped**, or **file** type
- Use **`id_tokens`** (OIDC) for short-lived cloud credentials instead of static keys
- **Runners**: instance / group / project; executors: Docker, Kubernetes, Shell, autoscaler
- **Review apps** use dynamic environments with `on_stop` and `auto_stop_in`
- **`resource_group`** prevents concurrent deployments to the same environment
- Reuse config with **`include`**, `extends`, anchors, and versioned **CI/CD Components**
- **`when: manual`** creates a manual gate (e.g. production deploy)

---

*Last updated: December 2026*
