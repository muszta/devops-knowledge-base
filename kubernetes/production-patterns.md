# Kubernetes Production Patterns

Running Kubernetes in **production** goes far beyond Deployments and Services. You need the right **workload controllers** for stateful, per-node, and batch workloads, **security** controls (RBAC, NetworkPolicies, Pod Security Standards), **observability** (metrics, logs, traces), **GitOps** delivery, a sane **multi-environment** strategy, **cost** control, and tested **backups**. This note collects the patterns that matter most, with an **EKS** focus.

---

## Workload Controllers Beyond Deployments

| Controller | Use Case | Key Behavior |
|---|---|---|
| **Deployment** | Stateless apps | Interchangeable Pods, rolling updates |
| **StatefulSet** | Databases, Kafka, ZooKeeper | Stable identity, ordered rollout, per-Pod storage |
| **DaemonSet** | Node agents (logging, monitoring, CNI) | One Pod per (matching) node |
| **Job** | One-off batch tasks, migrations | Runs to completion, retries on failure |
| **CronJob** | Scheduled tasks (backups, reports) | Creates Jobs on a cron schedule |

### StatefulSets
- Pods get **stable names** (`db-0`, `db-1`, ...) and stable DNS via a **headless Service** (`db-0.db.prod.svc.cluster.local`)
- `volumeClaimTemplates` create a **dedicated PVC per Pod** that survives rescheduling
- Ordered, graceful deployment and scaling (`podManagementPolicy: OrderedReady` by default, or `Parallel`)

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: db
spec:
  serviceName: db            # headless Service
  replicas: 3
  selector:
    matchLabels: { app: db }
  template:
    metadata:
      labels: { app: db }
    spec:
      containers:
        - name: postgres
          image: postgres:17
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        storageClassName: gp3
        resources:
          requests:
            storage: 50Gi
```

> ⚠️ Deleting or scaling down a StatefulSet does **not** delete its PVCs by default (configurable via `persistentVolumeClaimRetentionPolicy`). On AWS, prefer managed databases (RDS/Aurora) unless you have a strong reason, or use an operator (CloudNativePG, Strimzi).

### DaemonSets
- Run one Pod on every node (or a subset via `nodeSelector`/affinity); new nodes get one automatically
- Examples: Fluent Bit, node-exporter, CNI agents, CSI drivers, security agents
- Use **tolerations** to also run on tainted nodes (control-plane, GPU)

### Jobs & CronJobs

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: nightly-report
spec:
  schedule: "0 2 * * *"
  timeZone: "Europe/Budapest"
  concurrencyPolicy: Forbid          # Allow | Forbid | Replace
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 3
  jobTemplate:
    spec:
      backoffLimit: 3
      activeDeadlineSeconds: 3600
      ttlSecondsAfterFinished: 86400   # auto-cleanup
      template:
        spec:
          restartPolicy: OnFailure
          containers:
            - name: report
              image: myrepo/report:1.0
```

- `completions` / `parallelism` for parallel batch; **Indexed Jobs** give each Pod an index
- `restartPolicy` must be `OnFailure` or `Never` for Jobs

---

## RBAC (Role-Based Access Control)

| Object | Scope | Purpose |
|---|---|---|
| **Role** | Namespace | Set of permissions (verbs on resources) |
| **ClusterRole** | Cluster | Permissions cluster-wide or reusable across namespaces |
| **RoleBinding** | Namespace | Grants a Role/ClusterRole to subjects in one namespace |
| **ClusterRoleBinding** | Cluster | Grants a ClusterRole across all namespaces |
| **ServiceAccount** | Namespace | Identity for Pods |

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata:
  name: deployer
  namespace: prod
rules:
  - apiGroups: ["apps"]
    resources: ["deployments"]
    verbs: ["get", "list", "watch", "update", "patch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata:
  name: ci-deployer
  namespace: prod
subjects:
  - kind: ServiceAccount
    name: ci
    namespace: prod
roleRef:
  kind: Role
  name: deployer
  apiGroup: rbac.authorization.k8s.io
```

```bash
kubectl auth can-i delete pods -n prod --as=system:serviceaccount:prod:ci
```

- RBAC is **additive only** — there are no deny rules
- Least privilege: avoid `cluster-admin`, wildcards (`*`), and access to Secrets unless required
- Set `automountServiceAccountToken: false` for Pods that don't call the API

---

## NetworkPolicies

By default, **all Pods can talk to all Pods**. NetworkPolicies restrict traffic at L3/L4 — but only if the **CNI enforces them** (Calico, Cilium; AWS VPC CNI supports them when network policy is enabled).

```yaml
# 1. Default deny all ingress in the namespace
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: default-deny-ingress
  namespace: prod
spec:
  podSelector: {}
  policyTypes: ["Ingress"]
---
# 2. Allow only frontend → api on 8080
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-frontend-to-api
  namespace: prod
spec:
  podSelector:
    matchLabels: { app: api }
  policyTypes: ["Ingress"]
  ingress:
    - from:
        - podSelector:
            matchLabels: { app: frontend }
      ports:
        - protocol: TCP
          port: 8080
```

> ⚠️ When adding **egress** default-deny, remember to allow DNS (UDP/TCP 53 to CoreDNS) or everything breaks.

---

## Pod Security Standards (PSS)

**Pod Security Admission** (built in, replaced PodSecurityPolicy which was removed in v1.25) enforces three profiles via namespace labels:

| Profile | Description |
|---|---|
| **Privileged** | Unrestricted (system namespaces, CNI, etc.) |
| **Baseline** | Blocks known privilege escalations (hostNetwork, privileged containers, hostPath) |
| **Restricted** | Hardened: non-root, drop all capabilities, seccomp `RuntimeDefault`, no privilege escalation |

```bash
kubectl label namespace prod \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/warn=restricted \
  pod-security.kubernetes.io/audit=restricted
```

Restricted-compliant container `securityContext`:

```yaml
securityContext:
  runAsNonRoot: true
  allowPrivilegeEscalation: false
  readOnlyRootFilesystem: true
  capabilities: { drop: ["ALL"] }
  seccompProfile: { type: RuntimeDefault }
```

> 💡 For custom policies (required labels, allowed registries, image signatures), use **Kyverno**, **OPA Gatekeeper**, or built-in **ValidatingAdmissionPolicy** (CEL-based).

---

## Observability

| Pillar | Common Stack | AWS-Native Option |
|---|---|---|
| **Metrics** | Prometheus + Grafana (kube-prometheus-stack), metrics-server | Amazon Managed Prometheus + Managed Grafana, CloudWatch Container Insights |
| **Logs** | Fluent Bit / Vector → Loki, Elasticsearch/OpenSearch | Fluent Bit → CloudWatch Logs |
| **Traces** | OpenTelemetry Collector → Tempo / Jaeger | AWS X-Ray via ADOT |
| **Alerts** | Alertmanager → Slack/PagerDuty | CloudWatch Alarms |

- **kube-prometheus-stack** Helm chart installs Prometheus Operator, Prometheus, Alertmanager, Grafana, node-exporter, kube-state-metrics, and default dashboards/alerts
- Use `ServiceMonitor` / `PodMonitor` CRDs to scrape apps
- **OpenTelemetry** is the vendor-neutral standard for instrumenting apps
- Key signals: Golden Signals (latency, traffic, errors, saturation), Pod restarts, OOMKills, Pending Pods, node pressure

---

## GitOps with Argo CD / Flux

**GitOps**: Git is the single source of truth; an in-cluster agent **pulls** and continuously reconciles the desired state, detecting and correcting **drift**.

| | Argo CD | Flux |
|---|---|---|
| UI | Rich web UI | CLI-first (UIs available separately) |
| Model | `Application` / `ApplicationSet` CRDs | `GitRepository`/`OCIRepository` + `Kustomization` / `HelmRelease` |
| Multi-cluster | Hub-and-spoke from one Argo CD | Typically one Flux per cluster |
| Both | CNCF graduated, Helm & Kustomize support, auto-sync, pruning |  |

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: web-prod
  namespace: argocd
spec:
  project: default
  source:
    repoURL: https://github.com/example/k8s-manifests.git
    targetRevision: main
    path: apps/web/overlays/prod
  destination:
    server: https://kubernetes.default.svc
    namespace: prod
  syncPolicy:
    automated:
      prune: true
      selfHeal: true
    syncOptions: ["CreateNamespace=true"]
```

- CI builds/tests/pushes images; CD = updating the image tag in Git (manually, by PR, or with Argo CD Image Updater / Flux image automation)
- Use **App of Apps** or **ApplicationSets** to manage many apps and clusters

---

## Multi-Environment Strategy

| Approach | Pros | Cons |
|---|---|---|
| **Namespaces per env** in one cluster | Cheap, simple | Weak isolation, shared blast radius & upgrades |
| **Cluster per env** (dev / staging / prod) | Strong isolation, safe upgrade testing | More cost and management |
| **Account + cluster per env** (AWS) | Best isolation, separate IAM/billing | Most overhead — the common enterprise pattern |

- Keep manifests DRY with **Kustomize overlays** or **Helm values per environment**
- Promote the **same image digest** through environments — never rebuild per env
- Use **ResourceQuotas** and **LimitRanges** per namespace in shared clusters

---

## EKS Specifics

| Feature | Notes |
|---|---|
| **Managed control plane** | AWS runs apiserver/etcd across 3 AZs; you pay per cluster-hour |
| **Compute** | Managed node groups, self-managed nodes, **Fargate**, Karpenter, or **EKS Auto Mode** (AWS manages nodes, Karpenter, LB, storage add-ons) |
| **Networking** | **AWS VPC CNI** gives Pods real VPC IPs; watch IP exhaustion (prefix delegation, secondary CIDRs) |
| **Pod IAM** | **EKS Pod Identity** (simpler, recommended) or **IRSA** (OIDC-based) — never use node instance role for app permissions |
| **Cluster access** | **Access entries** (API-based) replace the legacy `aws-auth` ConfigMap |
| **Add-ons** | Managed add-ons: VPC CNI, CoreDNS, kube-proxy, EBS CSI driver, Pod Identity Agent |
| **Storage** | EBS CSI (gp3, RWO), EFS CSI (RWX), S3 Mountpoint CSI |
| **Upgrades** | One minor version at a time; control plane first, then add-ons and nodes; versions beyond standard support incur **extended support** fees |

```bash
eksctl create cluster --name prod --region eu-central-1 --enable-auto-mode
aws eks update-kubeconfig --name prod --region eu-central-1
```

---

## Cost Optimization

- **Right-size requests** (VPA recommendations, Goldilocks) — requests drive node count
- **Karpenter consolidation** + **Spot** for stateless workloads; **Graviton** (arm64) for better price/performance
- Savings Plans for baseline on-demand capacity
- Scale non-prod to zero off-hours (KEDA cron, kube-downscaler)
- Share ALBs with IngressGroups / one Gateway; avoid a LoadBalancer Service per app
- Watch **cross-AZ data transfer** and **NAT Gateway** costs (use VPC endpoints for ECR/S3)
- Cost visibility: **Kubecost / OpenCost**, AWS split cost allocation data for EKS

---

## Backup & Disaster Recovery with Velero

**Velero** backs up Kubernetes **resources** (to object storage such as S3) and **persistent volumes** (via CSI/EBS snapshots or file-level backup with Kopia).

```bash
velero install --provider aws --plugins velero/velero-plugin-for-aws:<PLUGIN_VERSION> \
  --bucket my-velero-backups --backup-location-config region=eu-central-1 \
  --snapshot-location-config region=eu-central-1

velero backup create prod-daily --include-namespaces prod --ttl 720h
velero schedule create prod-nightly --schedule "0 1 * * *" --include-namespaces prod
velero restore create --from-backup prod-daily
# <PLUGIN_VERSION>: pick the plugin release matching your Velero version (see the compatibility matrix in the plugin repo)
```

- Use cases: DR, cluster migration, namespace cloning, pre-upgrade safety net
- With GitOps, manifests are already in Git — Velero is mainly valuable for **PV data** and cluster state not in Git
- AWS Backup also supports EKS cluster backups
- **Test restores regularly** — an untested backup is not a backup

---

## Key Exam/Interview Points

- **StatefulSet** = stable identity + per-Pod PVCs via headless Service; **DaemonSet** = one Pod per node; **Job/CronJob** = run to completion / on schedule
- RBAC: **Role/RoleBinding** are namespaced, **ClusterRole/ClusterRoleBinding** are cluster-wide; RBAC is additive (no deny)
- Pods can talk to everything by default; **NetworkPolicies** need a CNI that enforces them; start with default-deny
- **Pod Security Admission** with **Baseline/Restricted** profiles replaced PodSecurityPolicy (removed in v1.25)
- Observability stack: **Prometheus + Grafana**, Fluent Bit + Loki/CloudWatch, **OpenTelemetry** for traces
- **GitOps** = pull-based reconciliation from Git (**Argo CD**, **Flux**) with drift correction
- Promote the **same image digest** across environments
- On EKS use **Pod Identity/IRSA** for Pod AWS permissions and **access entries** for cluster access
- **Velero** backs up cluster resources and volumes; always test restores

---

*Last updated: December 2026*
