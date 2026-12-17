# Kubernetes Scaling

**Scaling** in Kubernetes happens at two layers: **workload scaling** (more Pods or bigger Pods) and **infrastructure scaling** (more or bigger nodes). The main tools are the **Horizontal Pod Autoscaler (HPA)**, the **Vertical Pod Autoscaler (VPA)**, **KEDA** for event-driven scaling, and **Cluster Autoscaler** or **Karpenter** for nodes. **PodDisruptionBudgets** keep applications available while all this churn happens.

---

## The Scaling Layers

| Layer | Tool | Scales | Trigger |
|---|---|---|---|
| Pods (horizontal) | **HPA** | Replica count | CPU, memory, custom/external metrics |
| Pods (horizontal, events) | **KEDA** | Replica count, incl. **to zero** | Queue length, Kafka lag, cron, Prometheus, ... |
| Pods (vertical) | **VPA** | CPU/memory requests | Historical usage |
| Nodes | **Cluster Autoscaler** | Node group size | Pending (unschedulable) Pods |
| Nodes | **Karpenter** | Provisions right-sized nodes directly | Pending Pods, consolidation |

```
Load ↑ → HPA adds Pods → Pods Pending (no room) → Karpenter/CA adds nodes → Pods scheduled
Load ↓ → HPA removes Pods → nodes underutilized → Karpenter/CA removes nodes
```

---

## Manual Scaling

```bash
kubectl scale deployment web --replicas=5
kubectl scale statefulset db --replicas=3
kubectl scale deployment web --replicas=0     # stop all Pods, keep the Deployment
```

> ⚠️ If an HPA targets the workload, it will override manual replica changes. Also, don't set `spec.replicas` in your manifests/GitOps when using HPA — every sync would fight the autoscaler.

---

## Horizontal Pod Autoscaler (HPA)

- Built in (`autoscaling/v2`); requires **metrics-server** for CPU/memory
- Formula: `desiredReplicas = ceil(currentReplicas × currentMetric / targetMetric)`
- Utilization targets are a **percentage of the Pod's requests** — no requests, no CPU-based HPA
- Checks metrics every 15 seconds by default

```yaml
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: web
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: web
  minReplicas: 3
  maxReplicas: 30
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
    - type: Pods                       # custom metric via Prometheus Adapter
      pods:
        metric: { name: http_requests_per_second }
        target: { type: AverageValue, averageValue: "100" }
  behavior:
    scaleUp:
      stabilizationWindowSeconds: 0
      policies:
        - type: Percent
          value: 100
          periodSeconds: 60
    scaleDown:
      stabilizationWindowSeconds: 300  # wait 5 min before scaling down (avoid flapping)
```

```bash
kubectl autoscale deployment web --cpu-percent=70 --min=3 --max=30
kubectl get hpa -w
kubectl describe hpa web
```

### Metric Types

| Type | Source | Example |
|---|---|---|
| **Resource** | metrics-server | CPU / memory utilization |
| **ContainerResource** | metrics-server | CPU of a specific container (ignores sidecars) |
| **Pods** | Custom metrics API (Prometheus Adapter) | Requests/sec per Pod |
| **Object** | Custom metrics API | Requests/sec on an Ingress |
| **External** | External metrics API (KEDA, cloud adapters) | SQS queue depth |

> 💡 When multiple metrics are defined, HPA computes replicas for each and picks the **highest**.

---

## Vertical Pod Autoscaler (VPA)

- Add-on (kubernetes/autoscaler repo), not built in
- Recommends or sets **CPU/memory requests** based on observed usage — fixes over/under-provisioning

| updateMode | Behavior |
|---|---|
| **Off** | Recommendations only (great for right-sizing) |
| **Initial** | Applies requests only when Pods are created |
| **Recreate** | Evicts Pods to apply new requests |
| **InPlaceOrRecreate** | Uses in-place Pod resize when possible (newer VPA releases), falls back to eviction |

```yaml
apiVersion: autoscaling.k8s.io/v1
kind: VerticalPodAutoscaler
metadata:
  name: web
spec:
  targetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: web
  updatePolicy:
    updateMode: "Off"
  resourcePolicy:
    containerPolicies:
      - containerName: "*"
        minAllowed: { cpu: 100m, memory: 128Mi }
        maxAllowed: { cpu: 2, memory: 4Gi }
```

> ⚠️ Don't use VPA and HPA on the **same metric** (CPU/memory) for the same workload — they will fight. Combine VPA (requests) with HPA on custom/external metrics instead, or run VPA in `Off` mode for recommendations.

---

## KEDA (Kubernetes Event-Driven Autoscaling)

- CNCF graduated project; extends HPA with **60+ scalers** (SQS, Kafka, RabbitMQ, Prometheus, Redis, cron, PostgreSQL, ...)
- Can scale to and from **zero** replicas
- Creates and manages an HPA under the hood

```yaml
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: worker
spec:
  scaleTargetRef:
    name: worker               # Deployment name
  minReplicaCount: 0
  maxReplicaCount: 50
  cooldownPeriod: 300
  triggers:
    - type: aws-sqs-queue
      metadata:
        queueURL: https://sqs.eu-central-1.amazonaws.com/123456789012/jobs
        queueLength: "10"      # target messages per replica
        awsRegion: eu-central-1
      authenticationRef:
        name: keda-aws-auth    # TriggerAuthentication (e.g. Pod Identity)
```

- **ScaledJob** — spawns Kubernetes Jobs per batch of events instead of scaling a Deployment

---

## Cluster Autoscaler (CA)

- Watches for **Pending Pods** that can't be scheduled due to insufficient resources → increases the size of a **node group** (ASG on AWS)
- Scales down nodes that are underutilized (default < 50% requested) for ~10 minutes and whose Pods can be moved
- Works with predefined node groups — each group has a fixed instance type/shape

Things that **block scale-down**:
- Pods with restrictive PodDisruptionBudgets
- Pods using local storage (unless configured)
- Pods not managed by a controller
- `cluster-autoscaler.kubernetes.io/safe-to-evict: "false"` annotation

> 💡 CA scales on **requests**, not actual usage. Pods without requests can overload nodes without ever triggering scale-up.

---

## Karpenter

- Open-source node provisioner originally built by AWS, now a Kubernetes SIG Autoscaling project (v1 API stable); AWS and Azure providers available
- **Groupless** — picks the best instance type per batch of pending Pods directly via the EC2 Fleet API (no ASGs)
- Faster than CA; supports **Spot**, mixed architectures (arm64/Graviton), and **consolidation** (replacing nodes with cheaper/fewer ones)
- Powers **EKS Auto Mode** compute

```yaml
apiVersion: karpenter.sh/v1
kind: NodePool
metadata:
  name: default
spec:
  template:
    spec:
      requirements:
        - key: karpenter.sh/capacity-type
          operator: In
          values: ["spot", "on-demand"]
        - key: kubernetes.io/arch
          operator: In
          values: ["amd64", "arm64"]
        - key: karpenter.k8s.aws/instance-category
          operator: In
          values: ["c", "m", "r"]
      nodeClassRef:
        group: karpenter.k8s.aws
        kind: EC2NodeClass
        name: default
      expireAfter: 720h          # rotate nodes every 30 days
  limits:
    cpu: "1000"
  disruption:
    consolidationPolicy: WhenEmptyOrUnderutilized
    consolidateAfter: 1m
```

### Cluster Autoscaler vs. Karpenter

| | Cluster Autoscaler | Karpenter |
|---|---|---|
| Unit of scaling | Node groups (ASGs) | Individual nodes |
| Instance selection | Fixed per group | Dynamic per workload |
| Speed | Slower (ASG round-trip) | Faster (direct API) |
| Bin-packing / consolidation | Basic scale-down | Active consolidation |
| Cloud support | Many clouds | AWS, Azure (others via community) |

---

## PodDisruptionBudgets (PDB)

A **PDB** limits how many Pods of an app can be down at once during **voluntary disruptions** (node drains, upgrades, Karpenter consolidation, CA scale-down).

```yaml
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: web
spec:
  minAvailable: 2          # or maxUnavailable: 1 (use one, not both)
  selector:
    matchLabels:
      app: web
  unhealthyPodEvictionPolicy: AlwaysAllow   # don't let broken Pods block drains
```

- Does **not** protect against involuntary disruptions (node crash, OOM, hardware failure)
- `kubectl drain` respects PDBs and waits/fails if eviction would violate them

> ⚠️ A PDB with `maxUnavailable: 0` (or `minAvailable` equal to replicas) **blocks node drains forever** — cluster upgrades and autoscaler scale-downs will hang.

---

## Best Practices

- Always set **resource requests** — HPA, CA, and Karpenter all depend on them
- Use **readiness probes** so new replicas only receive traffic when ready
- Spread replicas with **topologySpreadConstraints** across zones and nodes
- Tune HPA `behavior` to scale up fast and scale down slowly
- Use **VPA in Off mode** or tools like Goldilocks to right-size requests
- Use Spot capacity for stateless/fault-tolerant workloads with PDBs and graceful shutdown (`terminationGracePeriodSeconds`, `preStop` hooks)
- Over-provision with low-priority "pause" Pods if you need instant headroom

---

## Key Exam/Interview Points

- **HPA** scales replicas; **VPA** scales requests; **CA/Karpenter** scale nodes
- HPA CPU utilization is a percentage of **requests** and requires **metrics-server**
- With multiple metrics, HPA picks the **largest** desired replica count
- Don't run **HPA and VPA on the same CPU/memory metric**
- **KEDA** enables event-driven scaling and **scale-to-zero**
- **Cluster Autoscaler** reacts to **Pending Pods** and resizes node groups; **Karpenter** provisions right-sized nodes directly and consolidates
- Node autoscalers scale on **requests**, not real utilization
- **PDBs** protect against **voluntary** disruptions only; overly strict PDBs block drains
- Don't hardcode `replicas` in GitOps manifests when an HPA manages the workload

---

*Last updated: December 2026*
