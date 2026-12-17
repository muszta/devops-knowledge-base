# Project: CI/CD Pipeline with GitHub Actions

A GitHub Actions workflow that **lints, tests, builds and pushes** the container image of the [dockerized app](../dockerized-app/). Images go to **GitHub Container Registry (GHCR)** using the built-in `GITHUB_TOKEN`, and optionally to **Amazon ECR** using **OIDC** — no long-lived cloud credentials stored anywhere.

---

## Goal

- Automate the "does it still work?" checks on every pull request
- Build and publish a versioned container image on every merge to `main`
- Use **least-privilege permissions** per job
- Authenticate to AWS with **OIDC federation** instead of access keys
- Speed things up with pip and Docker layer caching

---

## Architecture

```mermaid
flowchart LR
    pr["Pull request<br/>or push to main"] --> lint["lint<br/>ruff check + format"]
    pr --> test["test<br/>pytest"]
    lint --> build["build-and-push<br/>docker buildx"]
    test --> build
    build -->|"main only"| ghcr[("GHCR<br/>ghcr.io/&lt;owner&gt;/devops-demo-app")]
    build -->|"main only, if AWS_ROLE_ARN set"| ecr["push-to-ecr<br/>OIDC → IAM role"]
    ecr --> ecrrepo[("Amazon ECR<br/>&lt;AWS_ACCOUNT_ID&gt;.dkr.ecr.&lt;region&gt;.amazonaws.com/devops-demo-app")]
```

| Job | Runs on | What it does | Permissions |
|---|---|---|---|
| `lint` | PR + main | `ruff check` and `ruff format --check` | `contents: read` |
| `test` | PR + main | `pytest -v` (Redis is faked, no services needed) | `contents: read` |
| `build-and-push` | PR + main | Builds the image; **pushes only on main** | `packages: write` |
| `push-to-ecr` | main only, optional | Assumes an IAM role via OIDC, pushes to ECR | `id-token: write` |

### Image tags

| Tag | When |
|---|---|
| `sha-<short-sha>` | Every build (immutable, use this for deployments) |
| `latest` | Builds from the default branch |
| `pr-<number>` | Pull request builds (built, not pushed) |

### Triggers

- `push` / `pull_request` to `main`, **only** when files under `projects/dockerized-app/**` (or the workflow itself) change
- `workflow_dispatch` for manual runs
- `concurrency` cancels outdated runs on the same branch

---

## Prerequisites

- The repo hosted on GitHub with Actions enabled
- The [dockerized-app](../dockerized-app/) project in `projects/dockerized-app/` (the workflow uses that path)
- For the optional ECR job: an AWS account, an ECR repository and an IAM OIDC role (see below)

---

## How to Run

### 1. Activate the workflow

GitHub only runs workflows located in `.github/workflows/` at the repository root. This file lives here so it stays next to its documentation, so copy it:

```bash
mkdir -p .github/workflows
cp projects/github-actions-pipeline/ci.yml .github/workflows/ci.yml
git add .github/workflows/ci.yml
git commit -m "ci: add pipeline for dockerized-app"
git push
```

### 2. Watch it run

- Open a pull request that touches `projects/dockerized-app/` → `lint`, `test` and the image build run, nothing is pushed
- Merge to `main` → the image is pushed to `ghcr.io/<owner>/devops-demo-app`
- With the GitHub CLI: `gh run list` / `gh run watch`

### 3. Pull the image

```bash
docker pull ghcr.io/<owner>/devops-demo-app:latest
```

> 💡 New GHCR packages are **private** by default. Make it public under *Your profile → Packages → devops-demo-app → Package settings* if you want to pull without logging in (e.g. from a kind cluster).

### 4. (Optional) Enable the ECR push with OIDC

**a) Create the OIDC identity provider in IAM** (once per AWS account):

- Provider URL: `https://token.actions.githubusercontent.com`
- Audience: `sts.amazonaws.com`

**b) Create an ECR repository:**

```bash
aws ecr create-repository --repository-name devops-demo-app \
  --image-scanning-configuration scanOnPush=true
```

**c) Create an IAM role** with this trust policy (restricts it to `main` of your repo):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::<AWS_ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
          "token.actions.githubusercontent.com:sub": "repo:<GITHUB_OWNER>/<REPO_NAME>:ref:refs/heads/main"
        }
      }
    }
  ]
}
```

and a permissions policy that allows pushing to that one repository:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:CompleteLayerUpload",
        "ecr:InitiateLayerUpload",
        "ecr:PutImage",
        "ecr:UploadLayerPart"
      ],
      "Resource": "arn:aws:ecr:<AWS_REGION>:<AWS_ACCOUNT_ID>:repository/devops-demo-app"
    }
  ]
}
```

**d) Add repository variables** (*Settings → Secrets and variables → Actions → Variables*):

| Variable | Example |
|---|---|
| `AWS_ROLE_ARN` | `arn:aws:iam::<AWS_ACCOUNT_ID>:role/github-actions-ecr-push` |
| `AWS_REGION` | `eu-central-1` |

These are variables, not secrets — a role ARN is not sensitive, and without a valid OIDC token from *this* repo nobody can assume the role. If `AWS_ROLE_ARN` is not set, the `push-to-ecr` job is simply skipped.

---

## How to Clean Up

- Disable the workflow: *Actions → ci → ⋯ → Disable workflow*, or delete `.github/workflows/ci.yml`
- Delete GHCR images: *Your profile → Packages → devops-demo-app → Package settings → Delete*
- ECR (if used):

```bash
aws ecr delete-repository --repository-name devops-demo-app --force
```

- Remove the IAM role (and the OIDC provider if nothing else uses it)

---

## What I Learned

- `needs:` builds a small DAG — `lint` and `test` run in parallel, `build-and-push` waits for both
- `permissions:` at the top sets a read-only default; each job only gets the extra scope it needs (`packages: write`, `id-token: write`)
- **OIDC**: GitHub issues a short-lived signed token per run, AWS STS trades it for temporary credentials — nothing to rotate or leak. The `sub` condition in the trust policy is what limits *which* repo/branch can assume the role
- `paths:` filters avoid running the pipeline when only docs in other folders change
- `docker/metadata-action` generates consistent tags and OCI labels; immutable `sha-` tags are what you should deploy, `latest` is just a convenience
- `cache-from/cache-to: type=gha` reuses Docker layers between runs
- Building (but not pushing) on PRs catches broken Dockerfiles before merge

## Possible Improvements

- Scan the image with Trivy and fail on critical CVEs
- Sign images with `cosign` (keyless, also OIDC-based) and generate an SBOM / provenance attestation
- Pin actions to full commit SHAs and let Dependabot keep them updated
- Use a test matrix for multiple Python versions
- Add a deploy job that updates the image tag in `projects/kubernetes-microservices/kustomization.yaml` (GitOps with Argo CD / Flux)
- Use GitHub Environments with required reviewers for production deployments

---

*Last updated: December 2026*
