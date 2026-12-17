# GitHub Actions

**GitHub Actions** is GitHub's built-in CI/CD and automation platform. **Workflows** are YAML files in `.github/workflows/` that run **jobs** on **runners** in response to **events** (push, pull request, schedule, manual trigger, and more). Its huge **Marketplace** of reusable actions and tight integration with the repo make it the default choice for projects hosted on GitHub.

---

## Core Concepts

| Concept | Description |
|---|---|
| **Workflow** | Automated process defined in `.github/workflows/*.yml` |
| **Event / Trigger** | What starts a workflow (`push`, `pull_request`, `schedule`, ...) |
| **Job** | A set of steps that runs on one runner; jobs run **in parallel** by default |
| **Step** | A single shell command (`run`) or action (`uses`) inside a job |
| **Action** | Reusable unit of code (JavaScript, Docker, or composite) |
| **Runner** | Machine that executes a job (GitHub-hosted or self-hosted) |
| **Artifact** | Files persisted after a job (test reports, binaries) |

```
Workflow (ci.yml)
├── Job: lint     ──┐  (parallel)
├── Job: test     ──┤
└── Job: build  ◄───┘  needs: [lint, test]
     ├── Step: actions/checkout
     ├── Step: run: make build
     └── Step: actions/upload-artifact
```

> 💡 Each job runs on a **fresh runner** — files are not shared between jobs unless you use **artifacts** or **cache**.

---

## Triggers (`on:`)

```yaml
on:
  push:
    branches: [main]
    tags: ['v*']
    paths-ignore: ['docs/**', '**.md']
  pull_request:
    branches: [main]
  schedule:
    - cron: '0 3 * * 1'        # Mondays 03:00 UTC
  workflow_dispatch:           # manual "Run workflow" button
    inputs:
      environment:
        type: choice
        options: [staging, production]
  workflow_call:               # makes this a reusable workflow
  release:
    types: [published]
```

| Trigger | Use case |
|---|---|
| `push` / `pull_request` | CI on every change |
| `pull_request_target` | Runs in base-repo context (has secrets) — ⚠️ dangerous with fork code |
| `schedule` | Nightly builds, dependency checks (cron, UTC) |
| `workflow_dispatch` | Manual runs with inputs |
| `workflow_run` | Chain after another workflow completes |
| `repository_dispatch` | Trigger from an external system via API |
| `merge_group` | Required for GitHub merge queues |

---

## Jobs and Steps

```yaml
jobs:
  test:
    runs-on: ubuntu-latest
    timeout-minutes: 15
    if: github.event_name != 'schedule'
    defaults:
      run:
        working-directory: ./app
    steps:
      - uses: actions/checkout@v5
      - name: Install
        run: npm ci
      - name: Test
        run: npm test
        env:
          CI: true

  deploy:
    needs: test                # runs after test succeeds
    runs-on: ubuntu-latest
    steps:
      - run: echo "Deploying ${{ github.sha }}"
```

### Passing Data Between Steps/Jobs
```yaml
jobs:
  version:
    runs-on: ubuntu-latest
    outputs:
      tag: ${{ steps.meta.outputs.tag }}
    steps:
      - id: meta
        run: echo "tag=sha-${GITHUB_SHA::7}" >> "$GITHUB_OUTPUT"
  use:
    needs: version
    runs-on: ubuntu-latest
    steps:
      - run: echo "Tag is ${{ needs.version.outputs.tag }}"
```

### Useful Contexts & Expressions
| Expression | Value |
|---|---|
| `${{ github.sha }}` / `github.ref_name` | Commit SHA / branch or tag name |
| `${{ github.event_name }}` | Triggering event |
| `${{ secrets.MY_SECRET }}` | Encrypted secret |
| `${{ vars.MY_VAR }}` | Non-secret configuration variable |
| `${{ matrix.node }}` | Current matrix value |
| `if: success()` / `failure()` / `always()` / `cancelled()` | Status functions |

---

## Runners

| Type | Description | Notes |
|---|---|---|
| **GitHub-hosted** | `ubuntu-latest`, `windows-latest`, `macos-latest`, ARM (`ubuntu-24.04-arm`) | Fresh VM each job, free minutes for public repos |
| **Larger runners** | More CPU/RAM, GPU, static IPs | Paid, org/enterprise |
| **Self-hosted** | Your own VM, bare metal, or Kubernetes pods | Access to private networks; you manage it |
| **ARC** (Actions Runner Controller) | Autoscaling ephemeral self-hosted runners on Kubernetes | Recommended way to self-host at scale |

> ⚠️ Never use **self-hosted runners on public repos** — anyone can open a PR that runs code on your machine.

---

## Matrix Builds

Run the same job across combinations of versions/OSes in parallel.

```yaml
jobs:
  test:
    runs-on: ${{ matrix.os }}
    strategy:
      fail-fast: false
      max-parallel: 4
      matrix:
        os: [ubuntu-latest, windows-latest]
        node: [20, 22, 24]
        exclude:
          - os: windows-latest
            node: 20
        include:
          - os: ubuntu-latest
            node: 24
            coverage: true
    steps:
      - uses: actions/checkout@v5
      - uses: actions/setup-node@v4
        with:
          node-version: ${{ matrix.node }}
      - run: npm ci && npm test
```

---

## Caching and Artifacts

| | **Cache** | **Artifacts** |
|---|---|---|
| Purpose | Speed up jobs (dependencies) | Keep outputs (reports, binaries) |
| Shared across | Workflow runs (by key) | Jobs in the same run + download from UI |
| Retention | Evicted after 7 days unused / size limit | Default 90 days (configurable) |
| Action | `actions/cache` or `setup-*` built-in cache | `actions/upload-artifact` / `download-artifact` |

```yaml
- uses: actions/setup-node@v4
  with:
    node-version: 22
    cache: npm                  # built-in dependency caching

- uses: actions/cache@v4
  with:
    path: ~/.cache/pip
    key: pip-${{ runner.os }}-${{ hashFiles('**/requirements.txt') }}
    restore-keys: pip-${{ runner.os }}-

- uses: actions/upload-artifact@v4
  with:
    name: test-report
    path: reports/
    retention-days: 14
```

---

## Secrets and Variables

| Level | Scope |
|---|---|
| **Repository** | All workflows in the repo |
| **Environment** | Only jobs targeting that environment (can require approval) |
| **Organization** | Shared across selected repos |

- **Secrets** are encrypted and **masked** in logs; **variables** (`vars`) are plain-text config
- `GITHUB_TOKEN` is auto-generated per run — scope it down with `permissions:`
- Secrets are **not passed to workflows triggered by forks** (except `pull_request_target`)

```yaml
permissions:
  contents: read          # least privilege for GITHUB_TOKEN
  packages: write
```

> 💡 Set `permissions: contents: read` at the workflow top level and grant more only to the jobs that need it.

---

## Environments

Environments (`staging`, `production`) add **deployment protection rules**:
- **Required reviewers** (manual approval)
- **Wait timer** before deploy
- **Branch/tag restrictions** (e.g. only `main` can deploy to prod)
- Environment-scoped **secrets and variables**
- Deployment history and URL shown in the repo UI

```yaml
deploy-prod:
  runs-on: ubuntu-latest
  environment:
    name: production
    url: https://app.example.com
  concurrency:
    group: deploy-production
    cancel-in-progress: false
```

---

## Reusable Workflows & Composite Actions

| | Reusable workflow | Composite action |
|---|---|---|
| Defined in | `.github/workflows/x.yml` with `on: workflow_call` | `action.yml` with `runs.using: composite` |
| Called as | A **job** (`uses:` at job level) | A **step** |
| Contains | Multiple jobs, own runners | Steps only |
| Secrets | Passed explicitly or `secrets: inherit` | Via inputs |

```yaml
# .github/workflows/deploy.yml (reusable)
on:
  workflow_call:
    inputs:
      environment: { type: string, required: true }
    secrets:
      DEPLOY_KEY: { required: false }

# caller
jobs:
  deploy-staging:
    uses: my-org/shared-workflows/.github/workflows/deploy.yml@v2
    with:
      environment: staging
    secrets: inherit
```

---

## OIDC to AWS (No Long-Lived Keys)

GitHub issues a short-lived **OIDC token** per job; AWS STS exchanges it for temporary role credentials.

1. Create an IAM **OIDC identity provider**: `token.actions.githubusercontent.com`, audience `sts.amazonaws.com`
2. Create an IAM role with a trust policy restricted to your repo/branch/environment
3. Grant the workflow `id-token: write` and use `aws-actions/configure-aws-credentials`

```json
{
  "Effect": "Allow",
  "Principal": { "Federated": "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com" },
  "Action": "sts:AssumeRoleWithWebIdentity",
  "Condition": {
    "StringEquals": { "token.actions.githubusercontent.com:aud": "sts.amazonaws.com" },
    "StringLike":   { "token.actions.githubusercontent.com:sub": "repo:my-org/my-app:ref:refs/heads/main" }
  }
}
```

> ⚠️ Always restrict the **`sub`** claim. A trust policy with only the `aud` condition lets **any GitHub repo** assume your role.

---

## Full Example: Build, Test, and Push a Docker Image to ECR

```yaml
# .github/workflows/docker.yml
name: Build & Push Docker Image

on:
  push:
    branches: [main]
    tags: ['v*']
  pull_request:
    branches: [main]

permissions:
  contents: read

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

env:
  AWS_REGION: eu-central-1
  ECR_REPOSITORY: my-app

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v5
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: npm
      - run: npm ci
      - run: npm run lint
      - run: npm test -- --coverage
      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: coverage
          path: coverage/

  build-and-push:
    needs: test
    runs-on: ubuntu-latest
    if: github.event_name == 'push'          # don't push images for PRs
    environment: staging
    permissions:
      contents: read
      id-token: write                         # required for OIDC
    steps:
      - uses: actions/checkout@v5

      - name: Configure AWS credentials (OIDC)
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ vars.AWS_ROLE_ARN }}
          aws-region: ${{ env.AWS_REGION }}

      - name: Login to Amazon ECR
        id: ecr
        uses: aws-actions/amazon-ecr-login@v2

      - name: Docker metadata (tags & labels)
        id: meta
        uses: docker/metadata-action@v5
        with:
          images: ${{ steps.ecr.outputs.registry }}/${{ env.ECR_REPOSITORY }}
          tags: |
            type=sha,prefix=sha-,format=long
            type=semver,pattern={{version}}
            type=ref,event=branch

      - uses: docker/setup-buildx-action@v3

      - name: Build and push
        uses: docker/build-push-action@v6
        with:
          context: .
          push: true
          tags: ${{ steps.meta.outputs.tags }}
          labels: ${{ steps.meta.outputs.labels }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
          provenance: true
          sbom: true

      - name: Scan image with Trivy
        uses: aquasecurity/trivy-action@0.33.1
        with:
          image-ref: ${{ steps.ecr.outputs.registry }}/${{ env.ECR_REPOSITORY }}:sha-${{ github.sha }}
          severity: CRITICAL,HIGH
          exit-code: '1'
```

> 💡 `docker/metadata-action`'s `type=sha` uses the **short** SHA by default — `format=long` is set here so the Trivy step can reference the full `github.sha`.

> 💡 For supply-chain security, **pin third-party actions to a full commit SHA** (e.g. `uses: org/action@<40-char-sha>`) and let Dependabot update them.

---

## Key Exam/Interview Points

- Workflows live in **`.github/workflows/`**; jobs run **in parallel** unless linked with `needs`
- Each job gets a **fresh runner** — use **artifacts** (outputs) or **cache** (dependencies) to share files
- `workflow_dispatch` = manual trigger; `workflow_call` = reusable workflow; `schedule` uses **UTC cron**
- **Reusable workflows** are called as jobs; **composite actions** are called as steps
- Use **environments** for approvals, branch restrictions and scoped secrets
- Use **OIDC** (`id-token: write`) instead of storing AWS access keys; restrict the `sub` claim
- Limit `GITHUB_TOKEN` with **`permissions:`** (least privilege)
- **`pull_request_target`** + checking out PR code = classic security hole
- Never use **self-hosted runners** on public repositories
- **`concurrency`** prevents overlapping deployments
- Pin actions to a **commit SHA** for supply-chain safety

---

*Last updated: December 2026*
