# What is DevOps?

**DevOps** is a set of **cultural practices, processes, and tools** that bring software **development (Dev)** and IT **operations (Ops)** together to deliver software **faster, more reliably, and more safely**. It is not a job title or a single tool — it's a way of working built on **collaboration, automation, measurement, and continuous improvement** across the entire software lifecycle.

---

## Why DevOps Exists

### The "Wall of Confusion"
Traditionally, Dev and Ops had **conflicting goals**:

| Team | Goal | Incentive |
|---|---|---|
| **Development** | Ship new features quickly | Change |
| **Operations** | Keep systems stable | Stability (avoid change) |

This led to:
- Code "thrown over the wall" to Ops with little context
- Long, risky, infrequent releases (quarterly or yearly)
- Blame culture when things broke ("works on my machine")
- Manual, error-prone deployments and environment drift

### What DevOps Changes
- Shared ownership: **"You build it, you run it"**
- Small, frequent changes instead of big-bang releases
- Automation of builds, tests, infrastructure, and deployments
- Fast feedback loops from production back to development

> 💡 DevOps evolved from **Agile** (iterative development) and **Lean** (eliminating waste, flow). Agile fixed the Dev side; DevOps extends those ideas through to operations and production.

---

## The CALMS Framework

**CALMS** is a common model for assessing DevOps maturity:

| Pillar | Meaning | Examples |
|---|---|---|
| **C**ulture | Shared responsibility, trust, blameless learning | Blameless postmortems, cross-functional teams |
| **A**utomation | Automate repetitive, error-prone work | CI/CD pipelines, IaC, automated testing |
| **L**ean | Small batches, limit WIP, eliminate waste | Trunk-based development, value stream mapping |
| **M**easurement | Data-driven decisions | DORA metrics, SLOs, dashboards |
| **S**haring | Knowledge and tooling shared across teams | Docs, inner-source, shared runbooks |

> ⚠️ Buying tools (Jenkins, Kubernetes, Terraform) without changing culture is the most common DevOps failure — "DevOps-washing".

---

## The Three Ways (The Phoenix Project / DevOps Handbook)

1. **Flow** — Optimize the flow of work from Dev → Ops → Customer (small batches, fast pipelines, remove bottlenecks)
2. **Feedback** — Create fast feedback loops from right to left (monitoring, alerting, automated tests)
3. **Continual Learning & Experimentation** — Culture of experimentation, learning from failure, and improving daily work

---

## The DevOps Lifecycle (Infinity Loop)

```
   Plan → Code → Build → Test → Release → Deploy → Operate → Monitor
     ↑                                                           │
     └──────────────────────── Feedback ─────────────────────────┘
```

| Phase | Activities | Common Tools |
|---|---|---|
| **Plan** | Backlog, user stories, sprints | Jira, GitHub Issues, Linear |
| **Code** | Write code, review, version control | Git, GitHub, GitLab |
| **Build** | Compile, package, containerize | Maven, npm, Docker |
| **Test** | Unit, integration, security tests | pytest, JUnit, SonarQube, Trivy |
| **Release** | Versioning, artifact storage | GitHub Releases, Artifactory, ECR |
| **Deploy** | Push to environments | GitHub Actions, Argo CD, Jenkins |
| **Operate** | Run infra, scale, configure | Kubernetes, Terraform, Ansible |
| **Monitor** | Metrics, logs, traces, alerting | Prometheus, Grafana, OpenTelemetry |

---

## SDLC (Software Development Life Cycle)

The **SDLC** is the overall process of building software. Common models:

| Model | Description | DevOps Fit |
|---|---|---|
| **Waterfall** | Sequential phases (requirements → design → build → test → deploy) | Poor — slow feedback |
| **V-Model** | Waterfall with a test phase mapped to each dev phase | Poor |
| **Agile (Scrum/Kanban)** | Iterative, short cycles, continuous customer feedback | Good |
| **DevOps** | Agile + automated delivery + operations feedback | Best |

### Classic SDLC Phases
1. Requirements / Planning
2. Design / Architecture
3. Implementation (coding)
4. Testing
5. Deployment
6. Maintenance

### Key Delivery Practices

| Practice | Meaning |
|---|---|
| **Continuous Integration (CI)** | Merge code to main frequently; every change is built and tested automatically |
| **Continuous Delivery (CD)** | Every change that passes the pipeline is **deployable**; release to prod is a manual button |
| **Continuous Deployment** | Every passing change is deployed to production **automatically** — no human gate |
| **Infrastructure as Code (IaC)** | Infrastructure defined in version-controlled code (Terraform, CloudFormation) |
| **GitOps** | Git is the single source of truth; an agent (Argo CD, Flux) reconciles the cluster to match Git |
| **Shift Left** | Move testing and security earlier in the lifecycle |

> 💡 Continuous **Delivery** vs Continuous **Deployment** is a classic interview question: the difference is whether the production release is **manual** or **automatic**.

---

## DORA Metrics

The **DORA** (DevOps Research and Assessment) program, now part of Google Cloud, identified metrics that predict software delivery performance. Published yearly in the **State of DevOps / DORA report**.

### The Core Metrics

| Metric | Measures | Category |
|---|---|---|
| **Deployment Frequency** | How often you deploy to production | Throughput |
| **Lead Time for Changes** | Time from commit to running in production | Throughput |
| **Change Failure Rate** | % of deployments causing a failure in production | Stability |
| **Failed Deployment Recovery Time** (formerly MTTR) | How quickly you recover from a failed deployment | Stability |
| **Rework Rate** (added 2024) | % of deployments that are unplanned fixes for user-facing bugs | Stability |

### Performance Levels (approximate)

| Metric | Elite | High | Medium | Low |
|---|---|---|---|---|
| Deploy frequency | On demand (multiple/day) | Daily–weekly | Weekly–monthly | Monthly or less |
| Lead time | < 1 day | 1 day – 1 week | 1 week – 1 month | > 1 month |
| Change failure rate | ~5% | ~10–20% | ~10–20% | ~40%+ |
| Recovery time | < 1 hour | < 1 day | < 1 day – 1 week | > 1 week |

> 💡 The key DORA finding: **speed and stability are not trade-offs**. Elite teams deploy more often *and* have fewer failures.

> ⚠️ Don't turn DORA metrics into individual performance targets — they measure **team/system** performance (Goodhart's law).

---

## DevOps vs SRE vs Platform Engineering

| | **DevOps** | **SRE** | **Platform Engineering** |
|---|---|---|---|
| **What it is** | Culture & practices | A specific implementation of DevOps (Google, 2003) | Building internal products for developers |
| **Core question** | How do Dev & Ops collaborate? | How reliable should this service be? | How do we make developers self-sufficient? |
| **Key concepts** | CI/CD, automation, CALMS | SLIs, SLOs, error budgets, toil reduction | Internal Developer Platform (IDP), golden paths |
| **Output** | Faster, safer delivery | Reliable production systems | Self-service platform (e.g., Backstage portal) |
| **Typical tools** | GitHub Actions, Terraform, Docker | Prometheus, PagerDuty, chaos engineering | Backstage, Crossplane, Kubernetes, Port |

### SRE Key Terms

| Term | Definition |
|---|---|
| **SLI** (Service Level Indicator) | A measured metric, e.g., % of requests < 300 ms |
| **SLO** (Service Level Objective) | Internal target for an SLI, e.g., 99.9% availability per 30 days |
| **SLA** (Service Level Agreement) | External contract with penalties if missed |
| **Error Budget** | `100% − SLO` — allowed unreliability; when exhausted, freeze features and fix reliability |
| **Toil** | Manual, repetitive, automatable operational work (SREs aim for < 50%) |

```
SLO 99.9% over 30 days → error budget = 0.1% ≈ 43 minutes of downtime
```

> 💡 Google's framing: **"class SRE implements interface DevOps"**. Platform engineering is the 2020s answer to DevOps cognitive overload — instead of every dev team learning Kubernetes, a platform team provides **paved roads**.

---

## Common DevOps Practices & Culture

- **Blameless postmortems** — focus on systemic causes, not who to blame
- **Trunk-based development** — short-lived branches, frequent merges to main
- **Feature flags** — decouple deploy from release
- **Observability** — metrics, logs, and traces (the "three pillars"), often via OpenTelemetry
- **DevSecOps** — security integrated into every stage (SAST, DAST, SCA, image scanning, SBOMs)
- **Chaos engineering** — deliberately inject failures to test resilience
- **Everything as code** — infra, config, policy (OPA), pipelines, docs

---

## Key Exam/Interview Points

- DevOps is a **culture and set of practices**, not a tool or job title
- **CALMS** = Culture, Automation, Lean, Measurement, Sharing
- **The Three Ways** = Flow, Feedback, Continual Learning
- **Continuous Delivery** = deployable at any time (manual prod release); **Continuous Deployment** = automatic prod release
- The four classic **DORA metrics**: deployment frequency, lead time for changes, change failure rate, time to restore (now "failed deployment recovery time"); rework rate added in 2024
- DORA research shows **speed and stability improve together**
- **SRE** applies software engineering to operations using **SLIs, SLOs, and error budgets**
- **Error budget** = 100% − SLO; exhausting it should pause feature work
- **Platform engineering** builds an **Internal Developer Platform** with golden paths to reduce developer cognitive load
- **Shift left** = test and secure earlier; **GitOps** = Git as the source of truth with automated reconciliation

---

*Last updated: December 2026*
