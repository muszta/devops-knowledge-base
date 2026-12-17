# CI/CD Pipelines — Core Concepts

**CI/CD** (Continuous Integration / Continuous Delivery / Continuous Deployment) is the practice of **automating the path from a code commit to running software in production**. A **pipeline** is the automated sequence of stages — build, test, package, deploy — that every change flows through. Done well, CI/CD makes releases **small, frequent, repeatable, and boring**.

---

## CI vs CD vs Continuous Deployment

| Practice | What it automates | Ends with | Human gate? |
|---|---|---|---|
| **Continuous Integration (CI)** | Merge often, build + test every commit | A tested build / artifact | — |
| **Continuous Delivery (CD)** | Everything up to production, always releasable | Artifact deployed to staging, **ready** for prod | ✅ Manual approval to prod |
| **Continuous Deployment** | Everything, including production | Change live in production | ❌ Fully automated |

```
         Continuous Integration          Continuous Delivery        Continuous Deployment
   ┌──────────────────────────────┐ ┌──────────────────────────┐ ┌─────────────────────┐
   commit → build → unit test → package → deploy staging → tests → [approve] → deploy prod
                                                                    └── auto in Continuous Deployment
```

> 💡 "CD" is ambiguous — in interviews, clarify whether you mean **Delivery** (manual prod release) or **Deployment** (automatic prod release).

### CI Principles
- Everyone merges to the mainline **at least daily** (trunk-based development or short-lived branches)
- Every commit triggers an **automated build and test**
- **Fix a broken build immediately** — it's the team's top priority
- Keep the build **fast** (target < 10 minutes for feedback)

---

## Typical Pipeline Stages

| Stage | Purpose | Example tools |
|---|---|---|
| **Source** | Trigger on push / PR / tag | GitHub, GitLab, Bitbucket |
| **Build** | Compile, resolve dependencies | Maven, Gradle, npm, Go, `docker build` |
| **Static analysis** | Lint, format, code quality | ESLint, Pylint, SonarQube |
| **Unit tests** | Fast isolated tests + coverage | JUnit, pytest, Jest |
| **Security scans** | SAST, dependency (SCA), secrets, container image | Semgrep, CodeQL, Trivy, Snyk, gitleaks |
| **Package** | Produce a versioned, immutable artifact | Docker image, JAR, Helm chart, zip |
| **Publish** | Push artifact to a registry | ECR, GHCR, Nexus, Artifactory, S3 |
| **Deploy (staging)** | Deploy to a production-like env | Helm, Terraform, ArgoCD, CodeDeploy |
| **Integration / E2E tests** | Test the deployed system | Playwright, Cypress, Postman/Newman |
| **Approval** | Manual or policy gate | Environments, change management |
| **Deploy (prod)** | Release using a safe strategy | Blue/green, canary, rolling |
| **Verify / Monitor** | Smoke tests, metrics, auto-rollback | CloudWatch, Prometheus, Datadog |

> 💡 **Fail fast** — order stages so the cheapest, quickest checks run first (lint → unit tests → build → slower tests).

---

## Artifacts

An **artifact** is the output of the build — the thing you actually deploy.

- **Build once, deploy many** — the *same* artifact is promoted through dev → staging → prod; never rebuild per environment
- Artifacts must be **immutable** and **versioned** (semantic version, Git SHA, build number)
- Store them in an **artifact repository / registry**, not on build machines
- Configuration is injected **per environment at deploy time** (env vars, ConfigMaps, Parameter Store)

```
Tag examples:
  myapp:1.4.2            # semantic version (release)
  myapp:sha-3f9c2ab      # git commit SHA (traceable)
  myapp:latest           # ⚠️ mutable — avoid for deployments
```

> ⚠️ Deploying `:latest` makes rollbacks and audits nearly impossible. Pin by **version or digest** (`myapp@sha256:...`).

---

## Environments

| Environment | Purpose | Who deploys |
|---|---|---|
| **Local / Dev** | Developer experimentation | Developer / auto on branch |
| **Preview / Review** | Ephemeral env per pull request | Auto per PR, destroyed on merge |
| **Test / QA** | Integration & QA testing | Auto on merge to main |
| **Staging / Pre-prod** | Mirror of production — final validation | Auto, or on release tag |
| **Production** | Real users | Approval or automated with safeguards |

- Keep environments as **similar as possible** (same IaC, same artifact, different config) — "dev/prod parity"
- Use separate **cloud accounts/projects** per environment for blast-radius isolation
- Protect production with **approvals, branch restrictions, and limited credentials**

---

## Deployment Strategies

| Strategy | How it works | Rollback | Downtime | Cost | Risk |
|---|---|---|---|---|---|
| **Recreate** | Stop old, start new | Redeploy old | ✅ Yes | Low | High |
| **Rolling** | Replace instances in batches | Roll forward/back in batches | No | Low | Medium |
| **Blue/Green** | Run full new env (green) beside old (blue), switch traffic | Instant — switch back | No | 2× during deploy | Low |
| **Canary** | Send small % of traffic to new version, increase gradually | Fast — shift traffic back | No | Low–medium | Lowest |
| **A/B testing** | Route by user attributes to compare features | — | No | Medium | Business experiment |
| **Shadow** | Mirror real traffic to new version, discard responses | N/A | No | High | Very low |

### Blue/Green
```
          ┌──► Blue  (v1)  ◄── 100% traffic
Router ───┤
          └──► Green (v2)      0% → test → switch to 100%
```
- Switch via load balancer listener, DNS, or Kubernetes Service selector
- ⚠️ Database schema changes must be **backward compatible** (expand/contract pattern)

### Canary
```
v2: 1% → 10% → 50% → 100%   (pause & check error rate / latency at each step)
```
- Automate promotion/rollback based on metrics (Argo Rollouts, Flagger, CodeDeploy, ALB weighted target groups)

### Rolling
- Kubernetes default (`maxSurge`, `maxUnavailable`); ASG instance refresh
- Both versions serve traffic simultaneously during rollout — must be compatible

> 💡 **Feature flags** decouple *deploy* from *release*: ship code dark, then enable it for users gradually without a redeploy (LaunchDarkly, Unleash, AWS AppConfig).

---

## Secrets Management

| ✅ Do | ❌ Don't |
|---|---|
| Use the CI platform's secret store or a vault | Commit secrets to Git (even in private repos) |
| Use **OIDC / short-lived credentials** to the cloud | Store long-lived cloud access keys in CI |
| Scope secrets to environments / protected branches | Expose prod secrets to PRs from forks |
| Fetch at runtime from Secrets Manager / Vault | Bake secrets into Docker images |
| Rotate regularly and audit access | `echo` secrets in logs |
| Run secret scanning (gitleaks, push protection) | Rely on obscurity |

> ⚠️ Once a secret is pushed to Git, consider it **compromised** — rotate it, don't just delete the commit.

---

## The Testing Pyramid

```
            /\
           /E2E\          few — slow, brittle, expensive (UI, full system)
          /------\
         /Integr- \       some — services, DB, APIs together
        /  ation   \
       /------------\
      /  Unit tests  \    many — fast, isolated, cheap
     /________________\
```

| Level | Speed | Scope | Runs |
|---|---|---|---|
| **Unit** | ms | Single function/class | Every commit |
| **Integration / Contract** | seconds | Component + real dependencies (DB, queue) | Every commit / PR |
| **E2E / UI** | minutes | Whole system via UI/API | After deploy to staging |
| **Performance / Load** | minutes–hours | System under load | Nightly / pre-release |
| **Smoke** | seconds | "Is it alive?" checks | Right after every deploy |

> 💡 An inverted pyramid ("ice-cream cone" — mostly manual/E2E tests) leads to slow, flaky pipelines.

### Shift Left
Move quality and security checks **earlier** in the pipeline (and into the IDE/pre-commit hooks) — bugs found early are cheaper to fix. This is the heart of **DevSecOps**.

---

## GitOps

**GitOps** uses **Git as the single source of truth** for declarative infrastructure and application state. An agent in the cluster continuously **reconciles** actual state with the desired state in Git.

### Four Principles (OpenGitOps)
1. **Declarative** — desired state is described declaratively (YAML, Helm, Kustomize)
2. **Versioned and immutable** — stored in Git with full history
3. **Pulled automatically** — agents pull desired state from Git
4. **Continuously reconciled** — drift is detected and corrected

### Push vs Pull Deployment
| | Push (traditional CI/CD) | Pull (GitOps) |
|---|---|---|
| Who deploys | CI pipeline runs `kubectl`/`helm` | In-cluster agent (Argo CD, Flux) |
| Cluster credentials | Stored in CI | Stay inside the cluster |
| Drift detection | ❌ | ✅ Automatic |
| Rollback | Re-run old pipeline | `git revert` |
| Audit trail | CI logs | Git history |

```
Dev → PR to app repo → CI builds & pushes image → CI bumps tag in config repo (PR)
                                                         │
                                       Argo CD / Flux watches config repo
                                                         ▼
                                                Kubernetes cluster synced
```

---

## Pipeline Best Practices

- **Pipeline as code** — define pipelines in the repo (YAML/Jenkinsfile), reviewed like any code
- Keep pipelines **fast**: caching, parallel jobs, only run what changed
- **Idempotent, reproducible builds** — pin dependency and base image versions
- Make every deploy **traceable**: commit SHA → artifact → environment
- Automate **rollback** and practice it
- Track **DORA metrics**: deployment frequency, lead time for changes, change failure rate, time to restore (plus rework rate)
- Use **ephemeral runners** for isolation and security
- Sign artifacts and generate **SBOMs** / provenance (Sigstore cosign, SLSA) for supply-chain security

---

## Key Exam/Interview Points

- **CI** = integrate and test frequently; **Continuous Delivery** = always releasable, manual prod gate; **Continuous Deployment** = automatic to prod
- **Build once, deploy many** — promote the same immutable artifact across environments
- Never deploy mutable tags like `:latest`; use version or digest
- **Blue/green** = instant rollback, double infra; **canary** = gradual, metric-driven; **rolling** = batches, cheapest
- Schema changes must be **backward compatible** for zero-downtime strategies
- **Feature flags** separate deployment from release
- Prefer **OIDC short-lived credentials** over long-lived secrets in CI
- **Testing pyramid**: many unit, some integration, few E2E
- **GitOps** = Git as source of truth + pull-based reconciliation (Argo CD, Flux)
- **DORA metrics** measure delivery performance
- **Shift left** security: SAST, SCA, secret and image scanning inside the pipeline

---

*Last updated: December 2026*
