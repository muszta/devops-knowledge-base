# Helm

**Helm** is the **package manager for Kubernetes**. It bundles Kubernetes manifests into reusable, versioned packages called **charts**, renders them with **Go templates** and configurable **values**, and tracks each installation as a **release** with a revision history that supports **upgrades and rollbacks**. Helm is a CNCF graduated project; **Helm 4** (released November 2025) is the current major version, with Helm 3 still widely used.

---

## Core Concepts

| Term | Meaning |
|---|---|
| **Chart** | A package of templated Kubernetes manifests + metadata |
| **Values** | Configuration inputs that customize a chart (`values.yaml`, `-f`, `--set`) |
| **Release** | A specific installation of a chart in a cluster (one chart can be installed many times) |
| **Revision** | Each install/upgrade/rollback of a release creates a new numbered revision |
| **Repository** | Location where charts are published (HTTP index or **OCI registry**) |

- No server-side component (Tiller was removed in Helm 3) — Helm uses your **kubeconfig** and RBAC
- Release state is stored as **Secrets** in the release's namespace (`sh.helm.release.v1.<name>.v<rev>`)

### Helm 4 Highlights
- **Server-side apply** support for installs/upgrades (better field ownership and drift handling)
- New **plugin system** including WebAssembly-based plugins
- Improved resource readiness waiting (kstatus-based)
- Existing `apiVersion: v2` charts keep working; most Helm 3 commands are unchanged

> 💡 Check `helm version` — some flags and plugin behaviour differ between Helm 3 and Helm 4. Read the migration notes before upgrading CI pipelines.

---

## Chart Structure

```
mychart/
├── Chart.yaml          # chart metadata (name, version, appVersion, dependencies)
├── values.yaml         # default configuration values
├── values.schema.json  # optional JSON Schema to validate values
├── charts/             # packaged dependency charts (subcharts)
├── templates/          # templated Kubernetes manifests
│   ├── deployment.yaml
│   ├── service.yaml
│   ├── ingress.yaml
│   ├── hpa.yaml
│   ├── _helpers.tpl    # named template definitions (no output on its own)
│   ├── NOTES.txt       # printed after install
│   └── tests/          # test Pods run by `helm test`
├── crds/               # CRDs installed before templates (never upgraded/deleted by Helm)
└── .helmignore
```

### Chart.yaml

```yaml
apiVersion: v2
name: web
description: My web application
type: application        # or "library" (helpers only, not installable)
version: 1.3.0           # CHART version (SemVer) — bump on any chart change
appVersion: "2.7.1"      # version of the app it deploys (informational)
dependencies:
  - name: postgresql
    version: "16.x.x"
    repository: oci://registry-1.docker.io/bitnamicharts
    condition: postgresql.enabled
```

> ⚠️ `version` (chart) and `appVersion` (application) are different things — a common interview question.

---

## Values & Templating

### values.yaml

```yaml
replicaCount: 2
image:
  repository: myrepo/web
  tag: ""            # defaults to .Chart.AppVersion
  pullPolicy: IfNotPresent
service:
  type: ClusterIP
  port: 80
ingress:
  enabled: false
  host: app.example.com
resources:
  requests: { cpu: 100m, memory: 128Mi }
```

### Template Example

```yaml
# templates/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: {{ include "web.fullname" . }}
  labels:
    {{- include "web.labels" . | nindent 4 }}
spec:
  {{- if not .Values.autoscaling.enabled }}
  replicas: {{ .Values.replicaCount }}
  {{- end }}
  selector:
    matchLabels:
      {{- include "web.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      labels:
        {{- include "web.selectorLabels" . | nindent 8 }}
      annotations:
        checksum/config: {{ include (print $.Template.BasePath "/configmap.yaml") . | sha256sum }}
    spec:
      containers:
        - name: web
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag | default .Chart.AppVersion }}"
          resources:
            {{- toYaml .Values.resources | nindent 12 }}
          {{- with .Values.env }}
          env:
            {{- range $key, $val := . }}
            - name: {{ $key }}
              value: {{ $val | quote }}
            {{- end }}
          {{- end }}
```

### Built-in Objects

| Object | Contents |
|---|---|
| `.Values` | Merged values |
| `.Release` | `.Name`, `.Namespace`, `.Revision`, `.IsUpgrade`, `.IsInstall` |
| `.Chart` | Contents of Chart.yaml (`.Name`, `.Version`, `.AppVersion`) |
| `.Capabilities` | Cluster info (Kubernetes version, available API versions) |
| `.Files` | Access non-template files in the chart |
| `.Template` | Current template name/path |

### Common Functions
- `default`, `quote`, `required "msg" .Values.x`, `toYaml`, `nindent`, `indent`, `tpl`, `include`, `lookup`
- Control flow: `if/else`, `with` (changes scope), `range` (loops)
- `{{-` / `-}}` trim whitespace — the #1 source of broken YAML in charts
- Sprig library functions (`upper`, `b64enc`, `sha256sum`, `date`, ...)

> 💡 The `checksum/config` annotation trick forces a rolling restart whenever the ConfigMap content changes.

### Values Precedence (lowest → highest)
1. Chart's `values.yaml`
2. Parent chart values (for subcharts)
3. `-f / --values` files (later files win)
4. `--set` / `--set-string` / `--set-file` flags

---

## Repositories & OCI Registries

```bash
# Classic HTTP repositories
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
helm search repo prometheus
helm search hub nginx                     # Artifact Hub

# OCI registries (ECR, GHCR, Docker Hub, Harbor, ACR) — the modern default
helm registry login 123456789012.dkr.ecr.eu-central-1.amazonaws.com
helm package ./mychart                    # creates mychart-1.3.0.tgz
helm push mychart-1.3.0.tgz oci://123456789012.dkr.ecr.eu-central-1.amazonaws.com/charts
helm install web oci://123456789012.dkr.ecr.eu-central-1.amazonaws.com/charts/mychart --version 1.3.0
```

> 💡 OCI charts don't need `helm repo add` — you reference them directly by URL. Many projects now publish primarily via OCI.

---

## Release Lifecycle

```bash
# Install
helm install web ./mychart -n prod --create-namespace -f values-prod.yaml

# Idempotent install-or-upgrade (best for CI/CD)
helm upgrade --install web ./mychart -n prod -f values-prod.yaml \
  --set image.tag=2.7.2 --wait --timeout 5m --atomic

# Inspect
helm list -A
helm status web -n prod
helm history web -n prod
helm get values web -n prod              # user-supplied values
helm get manifest web -n prod            # rendered manifests

# Roll back
helm rollback web 4 -n prod              # to revision 4 (omit number for previous)

# Remove
helm uninstall web -n prod
```

| Flag | Effect |
|---|---|
| `--wait` | Wait until resources are ready before marking success |
| `--atomic` | Roll back automatically if the upgrade fails (implies `--wait`) |
| `--dry-run` | Render and validate without applying |
| `--reuse-values` / `--reset-then-reuse-values` | Control how previous values carry over on upgrade |
| `--create-namespace` | Create the target namespace if missing |

### Hooks
Annotate resources with `helm.sh/hook` to run them at lifecycle points: `pre-install`, `post-install`, `pre-upgrade`, `post-upgrade`, `pre-delete`, `pre-rollback`, `test`. Typical use: DB migration Job as a `pre-upgrade` hook.

---

## Creating & Testing a Chart

```bash
helm create mychart                         # scaffold with Deployment, Service, Ingress, HPA
helm lint ./mychart                         # static checks
helm template web ./mychart -f values-dev.yaml   # render locally to stdout
helm install web ./mychart --dry-run --debug
helm dependency update ./mychart            # fetch subcharts into charts/
helm test web -n dev                        # run templates/tests/ Pods
helm plugin install https://github.com/databus23/helm-diff
helm diff upgrade web ./mychart -f values-prod.yaml   # preview changes
```

> ⚠️ **CRDs in `crds/`** are installed once and never upgraded or deleted by Helm. Many charts manage CRDs via templates or separate charts instead — read the chart's docs.

---

## Helmfile & Alternatives

### Helmfile
Declarative spec for deploying **many releases** across environments.

```yaml
# helmfile.yaml
repositories:
  - name: prometheus-community
    url: https://prometheus-community.github.io/helm-charts
environments:
  dev: {}
  prod: {}
releases:
  - name: monitoring
    namespace: monitoring
    chart: prometheus-community/kube-prometheus-stack
    version: 75.x.x
    values:
      - values/monitoring-{{ .Environment.Name }}.yaml
```

```bash
helmfile -e prod diff
helmfile -e prod apply
```

### Kustomize
- Built into `kubectl` (`kubectl apply -k`); **template-free** — patches plain YAML
- **base** + **overlays** (dev/staging/prod) with patches, name prefixes, image tag overrides

```yaml
# overlays/prod/kustomization.yaml
resources:
  - ../../base
namespace: prod
images:
  - name: myrepo/web
    newTag: "2.7.2"
patches:
  - path: replicas-patch.yaml
```

| | Helm | Kustomize |
|---|---|---|
| Approach | Templating + packaging | Overlay patching of plain YAML |
| Distribution | Versioned charts in repos/OCI | Git directories |
| Release tracking / rollback | Yes | No (rely on Git/GitOps) |
| Learning curve | Go templates | Simple, but limited logic |
| Best for | Third-party software, reusable packages | Your own apps, environment variants |

> 💡 They combine well: Argo CD and Flux can render Helm charts and apply Kustomize patches on top. Other options: **cdk8s**, **Timoni** (CUE), **Jsonnet/Tanka**.

---

## Key Exam/Interview Points

- Helm = package manager; **chart** = package, **release** = installed instance, **revision** = version of a release
- Helm 3+ has **no Tiller**; release state is stored as **Secrets** in the release namespace
- `version` is the **chart** version; `appVersion` is the **application** version
- Values precedence: `values.yaml` < `-f` files < `--set`
- `helm upgrade --install --atomic --wait` is the standard CI/CD pattern
- `helm rollback <release> <revision>` restores a previous revision
- `helm template` renders locally; `helm lint` validates; `helm diff` previews upgrades
- **OCI registries** are the modern way to distribute charts
- CRDs in `crds/` are **never upgraded or deleted** by Helm
- **Kustomize** is template-free overlay patching, built into kubectl; **Helmfile** orchestrates many Helm releases

---

*Last updated: December 2026*
