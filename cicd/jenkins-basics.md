# Jenkins Basics

**Jenkins** is the open-source, self-hosted **automation server** that popularised CI/CD. Written in Java, it is extended by **2,000+ plugins** and defines pipelines as code in a **`Jenkinsfile`** (Groovy-based DSL). It is extremely flexible and runs anywhere, but **you own the operations** — upgrades, plugins, scaling, and security.

---

## Architecture

```
                 ┌───────────────────────────────┐
  Developers ──► │   Jenkins Controller          │  UI, scheduling, config,
  Webhooks   ──► │   (formerly "master")         │  plugins, credentials, build history
                 └──────────────┬────────────────┘
                                │ dispatches builds (SSH / inbound agent / cloud API)
           ┌────────────────────┼─────────────────────┐
           ▼                    ▼                     ▼
   Static agent (VM)   Docker agent (container)   Kubernetes pod agent
   label: linux        label: docker              (ephemeral, per build)
     └ executors          └ executors                └ containers
```

| Component | Role |
|---|---|
| **Controller** | Web UI, job config, scheduling, stores build history in `$JENKINS_HOME` |
| **Agent** (formerly "slave") | Machine/container that runs builds |
| **Executor** | A build slot on an agent (one concurrent build per executor) |
| **Label** | Tag used to select agents (`linux`, `docker`, `gpu`) |
| **Node** | Any machine that can run builds (controller or agent) |
| **Workspace** | Directory on the agent where a job's files are checked out |

### Agent Connection Methods
| Method | Description |
|---|---|
| **SSH** | Controller connects out to the agent over SSH |
| **Inbound (JNLP / WebSocket)** | Agent connects to the controller — works through firewalls/NAT |
| **Cloud plugins** | Provision agents on demand: **Kubernetes**, Docker, EC2, Azure VM |

> ⚠️ Set the controller's **number of executors to 0** — running builds on the controller is a security risk (builds could read `$JENKINS_HOME` and secrets).

> 💡 Ephemeral agents (Kubernetes pods, Docker) give clean, reproducible builds and scale automatically.

---

## Installation (Quick Start)

```bash
# Docker (LTS, JDK 21)
docker run -d --name jenkins -p 8080:8080 -p 50000:50000 \
  -v jenkins_home:/var/jenkins_home jenkins/jenkins:lts-jdk21

# Initial admin password
docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

- Port **8080** = web UI, port **50000** = inbound agent (TCP) connections
- Use the **LTS** release line in production; Jenkins requires **Java 17 or 21**
- On Kubernetes, install via the official **Helm chart** or the Jenkins Operator
- Back up **`$JENKINS_HOME`** — it contains everything (jobs, config, credentials, history)

---

## Job Types

| Job Type | Description | Use it? |
|---|---|---|
| **Freestyle** | Configured via UI forms (build steps, post-build actions) | Simple/legacy tasks only |
| **Pipeline** | Defined in a Jenkinsfile (inline or from SCM) | ✅ Standard |
| **Multibranch Pipeline** | Auto-creates a pipeline per branch/PR containing a Jenkinsfile | ✅ Recommended for apps |
| **Organization Folder** | Scans a GitHub org / Bitbucket project and creates multibranch jobs for every repo | ✅ At scale |

### Freestyle vs Pipeline
| | Freestyle | Pipeline |
|---|---|---|
| Definition | UI clicks | Code (`Jenkinsfile`) in Git |
| Version control / review | ❌ | ✅ |
| Complex flows (parallel, approvals, loops) | Limited | ✅ |
| Survives controller restart | ❌ | ✅ (durable) |
| Reusability | Copy jobs | Shared libraries |

---

## Declarative vs Scripted Pipeline

| | **Declarative** | **Scripted** |
|---|---|---|
| Syntax | Structured `pipeline { }` block | Plain Groovy `node { }` |
| Learning curve | Easier, opinionated | Harder, full Groovy power |
| Validation | Syntax checked before run | Fails at runtime |
| Recommended | ✅ Default choice | Edge cases (use `script { }` inside declarative instead) |

### Declarative Building Blocks
| Directive | Purpose |
|---|---|
| `pipeline` | Root block |
| `agent` | Where to run (`any`, `none`, `label`, `docker`, `kubernetes`) |
| `stages` / `stage` / `steps` | Units of work |
| `environment` | Environment variables (incl. `credentials()`) |
| `options` | `timeout`, `buildDiscarder`, `disableConcurrentBuilds`, `timestamps` |
| `parameters` | Build inputs (`string`, `choice`, `booleanParam`) |
| `triggers` | `cron`, `pollSCM`, `upstream` (prefer webhooks) |
| `tools` | Auto-installed tools (`maven`, `jdk`, `nodejs`) |
| `when` | Conditional stage (`branch`, `tag`, `changeRequest`, `expression`) |
| `parallel` / `matrix` | Concurrent stages / combinations |
| `input` | Manual approval |
| `post` | `always`, `success`, `failure`, `unstable`, `changed`, `cleanup` |

```groovy
// Minimal declarative pipeline
pipeline {
  agent any
  stages {
    stage('Build') { steps { sh 'make build' } }
    stage('Test')  { steps { sh 'make test' } }
  }
  post { always { junit 'reports/**/*.xml' } }
}
```

---

## Plugins

Almost everything in Jenkins is a plugin.

| Plugin | Purpose |
|---|---|
| **Pipeline** (workflow-aggregator) | Pipeline support |
| **Git** / **GitHub Branch Source** / **GitLab Branch Source** | SCM integration, multibranch, PR builds |
| **Credentials** / **Credentials Binding** | Secret storage and injection |
| **Kubernetes** | Dynamic pod agents |
| **Docker Pipeline** | `docker.build()`, `agent { docker }` |
| **Configuration as Code (JCasC)** | Configure Jenkins from YAML |
| **Job DSL** | Generate jobs from code |
| **Role-based Authorization Strategy** / **Matrix Authorization** | Access control |
| **Blue Ocean** | Modern UI (maintenance mode — prefer **Pipeline Graph View**) |
| **JUnit**, **Warnings NG**, **Coverage** | Test and quality reporting |
| **Slack / Email Extension** | Notifications |

> ⚠️ **Plugin sprawl is Jenkins' biggest operational risk** — every plugin is attack surface and an upgrade dependency. Install only what you need, keep them updated, and watch Jenkins security advisories.

> 💡 Manage Jenkins with **JCasC** (`jenkins.yaml`) + a pinned `plugins.txt` baked into a custom Docker image — the controller becomes reproducible and disposable.

---

## Credentials

Stored encrypted in `$JENKINS_HOME`, scoped **System** / **Global** / **folder**.

| Type | Use |
|---|---|
| Username with password | Registry, Git over HTTPS |
| Secret text | API tokens |
| Secret file | kubeconfig, service account JSON |
| SSH username with private key | Git over SSH, SSH deployments |
| Certificate | PKCS#12 client certs |

```groovy
environment {
  REGISTRY_CREDS = credentials('dockerhub')   // sets REGISTRY_CREDS_USR and REGISTRY_CREDS_PSW
}
steps {
  withCredentials([string(credentialsId: 'sonar-token', variable: 'SONAR_TOKEN')]) {
    sh 'sonar-scanner -Dsonar.token="$SONAR_TOKEN"'   // single quotes: shell expands, not Groovy
  }
}
```

> ⚠️ Use **single quotes** in `sh '...'` when referencing secrets. Groovy string interpolation (`"${SECRET}"`) leaks the secret into the process list and triggers a Jenkins warning.

> 💡 Prefer external secret stores (HashiCorp Vault, AWS Secrets Manager plugins) and **IAM roles / OIDC** for cloud access over static keys stored in Jenkins.

---

## Shared Libraries

Reuse pipeline code across many repos — stored in their own Git repo.

```
jenkins-shared-lib/
├── vars/
│   └── buildDockerImage.groovy   # global step: buildDockerImage(...)
├── src/org/acme/Utils.groovy     # Groovy classes
└── resources/templates/          # non-Groovy files (libraryResource)
```

```groovy
// vars/buildDockerImage.groovy
def call(Map cfg) {
  sh "docker build -t ${cfg.image}:${cfg.tag} ."
  sh "docker push ${cfg.image}:${cfg.tag}"
}
```

```groovy
// Jenkinsfile
@Library('jenkins-shared-lib@v1.4.0') _
pipeline {
  agent any
  stages {
    stage('Image') { steps { buildDockerImage(image: 'acme/app', tag: env.GIT_COMMIT) } }
  }
}
```

> 💡 Pin shared libraries to a **tag** (`@v1.4.0`) rather than a branch so library changes don't break every pipeline at once.

---

## Full Example Jenkinsfile

Multibranch pipeline running on Kubernetes pod agents: test, build and push a Docker image, deploy to staging automatically and to production after approval.

```groovy
pipeline {
  agent {
    kubernetes {
      yaml '''
        apiVersion: v1
        kind: Pod
        spec:
          containers:
          - name: node
            image: node:22-alpine
            command: ["sleep"]
            args: ["infinity"]
          - name: kaniko
            image: gcr.io/kaniko-project/executor:debug
            command: ["sleep"]
            args: ["infinity"]
            volumeMounts:
            - name: docker-config
              mountPath: /kaniko/.docker
          - name: helm
            image: alpine/helm:3
            command: ["sleep"]
            args: ["infinity"]
          volumes:
          - name: docker-config
            secret:
              secretName: registry-credentials
              items:
              - key: .dockerconfigjson
                path: config.json
      '''
    }
  }

  options {
    timeout(time: 30, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
    disableConcurrentBuilds()
    timestamps()
  }

  environment {
    REGISTRY = 'registry.example.com'
    IMAGE    = "${REGISTRY}/acme/my-app"
    TAG      = "${env.GIT_COMMIT.take(7)}"
  }

  stages {
    stage('Install') {
      steps {
        container('node') { sh 'npm ci' }
      }
    }

    stage('Quality') {
      parallel {
        stage('Lint') {
          steps { container('node') { sh 'npm run lint' } }
        }
        stage('Unit tests') {
          steps { container('node') { sh 'npm test -- --reporters=default --reporters=jest-junit' } }
          post { always { junit 'junit.xml' } }
        }
      }
    }

    stage('Build & Push Image') {
      when { anyOf { branch 'main'; buildingTag() } }
      steps {
        container('kaniko') {
          sh '''
            /kaniko/executor --context "$WORKSPACE" \
              --destination "$IMAGE:$TAG" \
              --cache=true
          '''
        }
      }
    }

    stage('Deploy to Staging') {
      when { branch 'main' }
      steps {
        container('helm') {
          withCredentials([file(credentialsId: 'kubeconfig-staging', variable: 'KUBECONFIG')]) {
            sh 'helm upgrade --install my-app ./chart -n staging --set image.tag="$TAG" --wait'
          }
        }
      }
    }

    stage('Approve Production') {
      when { buildingTag() }
      steps {
        timeout(time: 1, unit: 'HOURS') {
          input message: "Deploy ${env.TAG_NAME} to production?", ok: 'Deploy', submitter: 'release-managers'
        }
      }
    }

    stage('Deploy to Production') {
      when { buildingTag() }
      steps {
        container('helm') {
          withCredentials([file(credentialsId: 'kubeconfig-prod', variable: 'KUBECONFIG')]) {
            sh 'helm upgrade --install my-app ./chart -n production --set image.tag="$TAG" --wait'
          }
        }
      }
    }
  }

  post {
    success { echo "Build ${env.BUILD_NUMBER} succeeded" }
    failure {
      slackSend channel: '#ci', color: 'danger',
                message: "FAILED: ${env.JOB_NAME} #${env.BUILD_NUMBER} (${env.BUILD_URL})"
    }
    cleanup { cleanWs() }
  }
}
```

> 💡 Placing `input` in its own stage **without** holding a pod would be better on busy clusters — use `agent none` at the top and per-stage agents so no executor waits during approval.

> ⚠️ The original Kaniko project was archived by Google in 2025; use a maintained fork (e.g. Chainguard's) or **BuildKit rootless** / **Buildah** for new setups.

---

## When to Choose Jenkins

| ✅ Choose Jenkins when | ❌ Prefer GitHub Actions / GitLab CI when |
|---|---|
| Must be **fully self-hosted / air-gapped** | Code already lives on GitHub/GitLab |
| Complex, unusual workflows or legacy integrations | You want zero CI infrastructure to maintain |
| Existing large Jenkins estate and expertise | Small team, standard build/test/deploy needs |
| Many SCMs / tools to integrate via plugins | You want built-in security scanning, environments, OIDC |
| Need fine-grained control over build infrastructure | Fast onboarding and YAML simplicity matter |

Managed/enterprise options: **CloudBees CI** (commercial Jenkins). Modern alternatives: GitHub Actions, GitLab CI, CircleCI, Buildkite, Tekton, Argo Workflows.

---

## Key Exam/Interview Points

- **Controller** schedules and stores config; **agents** run builds; **executors** are build slots
- Set **controller executors to 0**; use ephemeral **Kubernetes/Docker agents**
- **Declarative pipeline** is the recommended syntax; scripted is raw Groovy
- **Multibranch Pipeline** auto-discovers branches and PRs with a `Jenkinsfile`
- `post` conditions: `always`, `success`, `failure`, `unstable`, `changed`, `cleanup`
- `input` step = manual approval gate; `when` = conditional stages; `parallel` = concurrency
- Secrets via the **Credentials plugin** + `credentials()` / `withCredentials`; use single-quoted `sh` strings
- **Shared libraries** (`vars/`, `src/`, `resources/`) reuse pipeline code — pin to a tag
- **JCasC** + pinned plugins = reproducible controller; back up `$JENKINS_HOME`
- Prefer **webhooks** over `pollSCM`
- Biggest downsides: **self-maintenance, plugin sprawl, security patching**

---

*Last updated: December 2026*
