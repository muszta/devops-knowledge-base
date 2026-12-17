# Kubernetes Core: Pods, Deployments & Services

**Kubernetes (K8s)** is an open-source **container orchestration** platform that schedules, scales, heals, and networks containerized workloads across a cluster of machines. You describe the **desired state** in declarative YAML manifests, and Kubernetes **controllers** continuously reconcile the actual state to match it. Pods, Deployments, and Services are the building blocks of almost every application running on Kubernetes.

---

## Cluster Architecture

A cluster consists of a **control plane** (the brain) and **worker nodes** (where workloads run).

### Control Plane Components

| Component | Role |
|---|---|
| **kube-apiserver** | Front door of the cluster; every component and `kubectl` talks to it via REST |
| **etcd** | Distributed key-value store holding all cluster state (back it up!) |
| **kube-scheduler** | Assigns new Pods to nodes based on resources, affinity, taints, etc. |
| **kube-controller-manager** | Runs controllers (Deployment, ReplicaSet, Node, Job, ...) that reconcile state |
| **cloud-controller-manager** | Integrates with the cloud provider (load balancers, node lifecycle, routes) |

### Node Components

| Component | Role |
|---|---|
| **kubelet** | Agent on every node; ensures the containers described in PodSpecs are running and healthy |
| **Container runtime** | Runs containers (containerd or CRI-O via the CRI); Docker Engine support (dockershim) was removed in v1.24 |
| **kube-proxy** | Programs Service networking rules (iptables/IPVS/nftables); some CNIs (e.g. Cilium) replace it with eBPF |
| **CNI plugin** | Provides Pod networking (Calico, Cilium, AWS VPC CNI, Flannel) |

> 💡 On managed services (EKS, GKE, AKS) the provider runs the control plane for you — you only manage worker nodes (or not even those, with Fargate / EKS Auto Mode / GKE Autopilot).

---

## Pods

- The **smallest deployable unit** in Kubernetes
- One or more containers that share a **network namespace** (same IP, talk via `localhost`) and can share **volumes**
- Pods are **ephemeral** — they get a new IP when recreated; never rely on Pod IPs directly
- You rarely create Pods directly; use a controller (Deployment, StatefulSet, Job)

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: web
  labels:
    app: web
spec:
  containers:
    - name: nginx
      image: nginx:1.27
      ports:
        - containerPort: 80
```

### Multi-Container Patterns

| Pattern | Description |
|---|---|
| **Init container** | Runs to completion before app containers start (migrations, waiting for dependencies) |
| **Sidecar** | Helper running alongside the app (log shipper, proxy); native sidecars = init containers with `restartPolicy: Always` (stable since v1.33) |
| **Ambassador / Adapter** | Proxy outbound connections / normalize output |

### Pod Lifecycle Phases
`Pending` → `Running` → `Succeeded` / `Failed` (plus `Unknown`). Common error states seen in `kubectl get pods`: `CrashLoopBackOff`, `ImagePullBackOff`, `OOMKilled`, `CreateContainerConfigError`.

---

## ReplicaSets

- Ensures a specified **number of identical Pod replicas** is running at all times
- Uses a **label selector** to identify the Pods it owns
- You almost never manage ReplicaSets directly — **Deployments** create and manage them

---

## Deployments

A **Deployment** manages ReplicaSets to provide declarative updates, rolling updates, and rollbacks for stateless apps.

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: prod
spec:
  replicas: 3
  selector:
    matchLabels:
      app: web
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 25%        # extra Pods allowed during update
      maxUnavailable: 0    # never drop below desired count
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: web
          image: myrepo/web:1.4.2
          ports:
            - containerPort: 8080
          resources:
            requests: { cpu: 250m, memory: 256Mi }
            limits:   { memory: 512Mi }
          readinessProbe:
            httpGet: { path: /ready, port: 8080 }
            periodSeconds: 5
          livenessProbe:
            httpGet: { path: /healthz, port: 8080 }
            initialDelaySeconds: 10
```

### Update Strategies

| Strategy | Behavior |
|---|---|
| **RollingUpdate** (default) | Gradually replaces old Pods with new ones; zero downtime when probes are correct |
| **Recreate** | Kills all old Pods before creating new ones; causes downtime but avoids running two versions at once |

> 💡 Blue/green and canary are not built-in strategies — implement them with two Deployments + Service/Ingress switching, or tools like **Argo Rollouts** / **Flagger**.

### Rollouts & Rollbacks

```bash
kubectl set image deployment/web web=myrepo/web:1.5.0   # trigger a rollout
kubectl rollout status deployment/web                   # watch progress
kubectl rollout history deployment/web                  # list revisions
kubectl rollout undo deployment/web                     # roll back to previous
kubectl rollout undo deployment/web --to-revision=3     # roll back to specific revision
kubectl rollout restart deployment/web                  # restart all Pods (e.g. pick up new Secret)
kubectl rollout pause|resume deployment/web
```

- A rollout is triggered **only when the Pod template changes** (`spec.template`)
- `revisionHistoryLimit` (default 10) controls how many old ReplicaSets are kept

---

## Services

Pods come and go; a **Service** provides a **stable virtual IP and DNS name** that load-balances to the healthy Pods matching its selector.

| Type | Reachable From | Use Case |
|---|---|---|
| **ClusterIP** (default) | Inside the cluster only | Internal service-to-service traffic |
| **NodePort** | `<NodeIP>:<30000–32767>` | Simple external access, dev/test, behind an external LB |
| **LoadBalancer** | Cloud load balancer public/private IP | Expose a service externally on cloud (NLB on AWS) |
| **ExternalName** | DNS CNAME to an external host | Alias an external service (e.g. RDS endpoint) |
| **Headless** (`clusterIP: None`) | DNS returns individual Pod IPs | StatefulSets, client-side load balancing, service discovery |

```yaml
apiVersion: v1
kind: Service
metadata:
  name: web
  namespace: prod
spec:
  type: ClusterIP
  selector:
    app: web          # routes to Pods with this label
  ports:
    - port: 80        # Service port
      targetPort: 8080  # container port
```

- DNS name: `web.prod.svc.cluster.local` (or just `web` from the same namespace)
- Only Pods that pass their **readiness probe** receive traffic (tracked in **EndpointSlices**)
- LoadBalancer builds on NodePort, which builds on ClusterIP

> ⚠️ One `LoadBalancer` Service = one cloud load balancer = extra cost. For many HTTP services, use a single **Ingress** / **Gateway** instead.

---

## ConfigMaps & Secrets

| | ConfigMap | Secret |
|---|---|---|
| Purpose | Non-sensitive config (env vars, config files) | Sensitive data (passwords, tokens, TLS keys) |
| Encoding | Plain text | **base64** (encoding, *not* encryption!) |
| Size limit | 1 MiB | 1 MiB |

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: db-credentials
type: Opaque
stringData:            # plain values; stored base64-encoded
  DB_PASSWORD: change-me
---
# Consuming in a container
envFrom:
  - configMapRef: { name: app-config }
env:
  - name: DB_PASSWORD
    valueFrom:
      secretKeyRef: { name: db-credentials, key: DB_PASSWORD }
```

- Mount as **environment variables** (read at start only) or **volumes** (updated in place, eventually)
- Enable **encryption at rest** for etcd (EKS supports envelope encryption with KMS)
- Prefer external secret stores: **External Secrets Operator**, **Secrets Store CSI Driver**, **Sealed Secrets**, or SOPS for GitOps

> ⚠️ Never commit raw Secret manifests to Git — base64 is trivially reversible.

---

## Namespaces

- Virtual clusters for **isolating** teams, apps, or environments
- Scope for names, RBAC, ResourceQuotas, LimitRanges, NetworkPolicies
- Default namespaces: `default`, `kube-system`, `kube-public`, `kube-node-lease`
- Some resources are **cluster-scoped** (Nodes, PersistentVolumes, ClusterRoles, StorageClasses)

```bash
kubectl create namespace staging
kubectl config set-context --current --namespace=staging
```

---

## Labels & Selectors

- **Labels** — key/value pairs on objects used for grouping and selection (`app=web`, `env=prod`, `tier=frontend`)
- **Annotations** — non-identifying metadata for tools (build info, ingress config)
- **Selectors** — how Services, Deployments, NetworkPolicies find their targets

```bash
kubectl get pods -l app=web,env=prod
kubectl get pods -l 'env in (staging,prod)'
```

> 💡 Use the recommended labels: `app.kubernetes.io/name`, `app.kubernetes.io/instance`, `app.kubernetes.io/version`, `app.kubernetes.io/part-of`.

---

## Probes

| Probe | Question It Answers | On Failure |
|---|---|---|
| **startupProbe** | Has the app finished starting? | Other probes wait; container killed if it never succeeds |
| **readinessProbe** | Can it serve traffic right now? | Removed from Service endpoints (not restarted) |
| **livenessProbe** | Is it stuck/deadlocked? | Container **restarted** |

Probe mechanisms: `httpGet`, `tcpSocket`, `exec`, `grpc`.

> ⚠️ Don't make liveness probes check downstream dependencies (DB, other services) — a DB outage would restart every Pod in a cascade.

---

## Resource Requests & Limits

| | Requests | Limits |
|---|---|---|
| Meaning | Guaranteed minimum; used by the **scheduler** | Hard maximum enforced at runtime |
| CPU exceeded | — | **Throttled** |
| Memory exceeded | — | Container **OOMKilled** |

### QoS Classes
| Class | Condition | Eviction Priority |
|---|---|---|
| **Guaranteed** | requests = limits for CPU & memory in all containers | Last |
| **Burstable** | At least one request/limit set | Middle |
| **BestEffort** | No requests or limits | First |

- CPU units: `1` = 1 vCPU, `500m` = half a core; memory: `Mi`, `Gi`
- Common practice: always set memory request = limit; set CPU requests but often omit CPU limits to avoid throttling
- **In-place Pod resize** (changing resources without recreating the Pod) is GA since v1.35
- Use **LimitRange** for namespace defaults and **ResourceQuota** to cap total namespace usage

---

## Essential kubectl Commands

```bash
# Inspect
kubectl get pods -o wide                  # Pods with node & IP
kubectl get all -n prod                   # common resources in a namespace
kubectl describe pod <pod>                # events, probe failures, scheduling issues
kubectl logs <pod> -c <container> -f      # stream logs
kubectl logs <pod> --previous             # logs of crashed container
kubectl get events --sort-by=.lastTimestamp
kubectl top pods / kubectl top nodes      # needs metrics-server

# Act
kubectl apply -f manifest.yaml            # declarative create/update
kubectl diff -f manifest.yaml             # preview changes
kubectl delete -f manifest.yaml
kubectl exec -it <pod> -- sh              # shell into a container
kubectl debug -it <pod> --image=busybox   # ephemeral debug container
kubectl port-forward svc/web 8080:80      # local access to a Service
kubectl scale deployment web --replicas=5

# Generate YAML quickly
kubectl create deployment web --image=nginx --dry-run=client -o yaml > deploy.yaml
kubectl expose deployment web --port=80 --target-port=8080 --dry-run=client -o yaml
kubectl explain deployment.spec.strategy  # built-in API docs
```

---

## Key Exam/Interview Points

- The **control plane** = apiserver, etcd, scheduler, controller-manager; **nodes** run kubelet, container runtime, kube-proxy
- **etcd** holds all cluster state — losing it without backup means losing the cluster
- A **Pod** is the smallest unit; containers in it share network and storage
- **Deployment → ReplicaSet → Pods**; rollouts happen only when `spec.template` changes
- `kubectl rollout undo` rolls back to the previous ReplicaSet revision
- **ClusterIP** is internal, **NodePort** opens a port on every node, **LoadBalancer** provisions a cloud LB, **headless** returns Pod IPs
- Services find Pods via **label selectors**; only **ready** Pods receive traffic
- **Secrets are base64-encoded, not encrypted** — enable etcd encryption and use external secret managers
- **Readiness** failure removes from endpoints; **liveness** failure restarts the container
- CPU over limit = **throttled**; memory over limit = **OOMKilled**
- Requests drive **scheduling**; QoS classes drive **eviction order**

---

*Last updated: December 2026*
