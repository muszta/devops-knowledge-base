# Project: Kubernetes Microservices Setup

Deploy the [dockerized app](../dockerized-app/) and its Redis backend to a local **Kubernetes** cluster (kind or minikube) with plain manifests tied together by **Kustomize**: namespace, ConfigMap, Deployments with probes and resource limits, Services, an Ingress and a HorizontalPodAutoscaler.

---

## Goal

- Run a two-service app (API + cache) on Kubernetes the "proper" way, not just `kubectl run`
- Practice the core objects: Namespace, ConfigMap, Deployment, Service, Ingress, HPA
- Configure **startup / readiness / liveness probes** and **requests / limits**
- Harden pods to the **restricted Pod Security Standard** (non-root, read-only filesystem, no capabilities)
- Use **Kustomize** to apply everything with one command and swap image tags without editing manifests

---

## Architecture

```mermaid
flowchart LR
    user([Browser / curl]) -->|"http://demo.localtest.me"| ing

    subgraph cluster["Kubernetes cluster (kind / minikube)"]
        ing["Ingress controller<br/>(ingress-nginx)"]
        subgraph ns["namespace: devops-demo"]
            ingress["Ingress<br/>demo.localtest.me"]
            svc["Service devops-demo-app<br/>ClusterIP :80"]
            subgraph dep["Deployment devops-demo-app (HPA: 2-5 replicas)"]
                p1["pod :8000"]
                p2["pod :8000"]
            end
            cm[["ConfigMap<br/>devops-demo-app-config"]]
            rsvc["Service redis<br/>ClusterIP :6379"]
            redis[("Deployment redis<br/>1 replica")]
        end
    end

    ing --> ingress --> svc
    svc --> p1 & p2
    cm -.->|envFrom| p1 & p2
    p1 & p2 -->|"REDIS_HOST=redis"| rsvc --> redis
```

### Files

| File | Kind | Purpose |
|---|---|---|
| `namespace.yaml` | Namespace | `devops-demo`, enforces the `restricted` Pod Security Standard |
| `configmap.yaml` | ConfigMap | `APP_NAME`, `APP_VERSION`, `REDIS_HOST`, `REDIS_PORT` |
| `app-deployment.yaml` | Deployment | The FastAPI app: probes on `/health`, requests/limits, hardened security context |
| `app-service.yaml` | Service | ClusterIP `:80` → container port `8000` |
| `redis.yaml` | Deployment + Service | Redis 7 (single replica, `emptyDir` storage) |
| `ingress.yaml` | Ingress | Routes `demo.localtest.me` to the app Service |
| `hpa.yaml` | HorizontalPodAutoscaler | 2–5 replicas at 70% CPU |
| `kustomization.yaml` | Kustomization | Applies everything, sets namespace, labels and image tag |
| `kind-config.yaml` | kind Cluster | Maps host ports 80/443 into the cluster for the ingress controller |

> 💡 `*.localtest.me` is a public DNS name that always resolves to `127.0.0.1`, so the Ingress works without editing your hosts file.

---

## Prerequisites

- [Docker Desktop](https://docs.docker.com/get-docker/)
- [kubectl](https://kubernetes.io/docs/tasks/tools/) (includes Kustomize via `kubectl apply -k`)
- **One of:** [kind](https://kind.sigs.k8s.io/docs/user/quick-start/#installation) or [minikube](https://minikube.sigs.k8s.io/docs/start/)
- The app image built locally from the [dockerized-app](../dockerized-app/) project:

```bash
cd projects/dockerized-app
docker build -t devops-demo-app:1.0.0 .
cd ../kubernetes-microservices
```

---

## How to Run

### Option A: kind

```bash
# 1. Create the cluster (with ports 80/443 mapped to localhost)
kind create cluster --name devops-demo --config kind-config.yaml

# 2. Load the local image into the cluster (no registry needed)
kind load docker-image devops-demo-app:1.0.0 --name devops-demo

# 3. Install the ingress-nginx controller (kind-specific manifest)
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml
kubectl wait --namespace ingress-nginx --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller --timeout=120s

# 4. Install metrics-server (needed by the HPA); kind needs --kubelet-insecure-tls
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl patch deployment metrics-server -n kube-system --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'

# 5. Deploy the app
kubectl apply -k .
```

### Option B: minikube

```bash
# 1. Start the cluster and enable the add-ons
minikube start -p devops-demo
minikube -p devops-demo addons enable ingress
minikube -p devops-demo addons enable metrics-server

# 2. Load the local image
minikube -p devops-demo image load devops-demo-app:1.0.0

# 3. Deploy the app
kubectl apply -k .

# 4. Expose the ingress on 127.0.0.1 (keep this running in a separate terminal)
minikube -p devops-demo tunnel
```

### Verify

```bash
kubectl get all,ingress,hpa,configmap -n devops-demo
kubectl rollout status deployment/devops-demo-app -n devops-demo

curl http://demo.localtest.me/health
curl http://demo.localtest.me/      # run several times: "hostname" changes (load balancing), "visits" keeps counting
```

No ingress? Port-forward the Service instead:

```bash
kubectl port-forward -n devops-demo svc/devops-demo-app 8080:80
curl http://localhost:8080/
```

### Things to try

```bash
# Watch the HPA (TARGETS shows CPU usage once metrics-server is ready)
kubectl get hpa -n devops-demo -w

# Generate load from inside the cluster to trigger scaling
kubectl run load -n devops-demo --rm -it --restart=Never --image=busybox:1.37 \
  --overrides='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":65534,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"load","image":"busybox:1.37","command":["sh","-c","while true; do wget -q -O- http://devops-demo-app/ >/dev/null; done"],"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}'

# Zero-downtime rolling update (maxUnavailable: 0)
kubectl rollout restart deployment/devops-demo-app -n devops-demo

# Kill Redis and watch the app degrade gracefully ("visits": null) instead of failing
kubectl delete pod -n devops-demo -l app.kubernetes.io/name=redis

# Render the final manifests without applying
kubectl kustomize .
```

> 💡 The load generator needs that long `--overrides` because the namespace enforces the **restricted** Pod Security Standard — a plain `kubectl run` gets rejected. A good lesson in itself.

### Deploying the CI image instead of the local one

Point the `images:` entry in `kustomization.yaml` at the image pushed by the [GitHub Actions pipeline](../github-actions-pipeline/):

```yaml
images:
  - name: devops-demo-app
    newName: ghcr.io/<owner>/devops-demo-app
    newTag: sha-<short-sha>
```

(If the GHCR package is private, create an `imagePullSecret` and reference it in the Deployment.)

---

## How to Clean Up

```bash
# Remove the app only
kubectl delete -k .

# Or delete the whole cluster
kind delete cluster --name devops-demo
# minikube:
minikube delete -p devops-demo
```

---

## What I Learned

- **Probes do different jobs**: `startupProbe` gives the app time to boot, `readinessProbe` controls whether a pod receives traffic, `livenessProbe` restarts a stuck container
- The HPA scales on CPU **relative to the request**, so a pod without `resources.requests` can't be autoscaled
- Services give stable DNS names — the app just uses `REDIS_HOST=redis`, exactly like in Docker Compose
- `envFrom` + a ConfigMap keeps configuration out of the image; the same image runs everywhere
- Named ports (`targetPort: http`) decouple Services from container port numbers
- The **restricted** Pod Security Standard requires non-root, `allowPrivilegeEscalation: false`, dropped capabilities and a seccomp profile — the numeric `USER 10001` in the Dockerfile is what makes `runAsNonRoot` work
- `readOnlyRootFilesystem: true` needs writable `emptyDir` mounts for anything that writes (`/tmp`, `/data`)
- Kustomize's `images:` lets CI/CD bump the tag without touching the Deployment YAML
- Redis is **stateful** — scaling it is not just `replicas: 3`

## Possible Improvements

- Run Redis as a **StatefulSet** with a PersistentVolumeClaim (or use the Bitnami/official Helm chart)
- Add **NetworkPolicies** so only the app pods can reach Redis
- Add a **PodDisruptionBudget** and `topologySpreadConstraints` for the app
- Split into Kustomize `base/` + `overlays/dev` and `overlays/prod`
- TLS on the Ingress with cert-manager
- Migrate from Ingress to the **Gateway API** — note that the community `ingress-nginx` controller was retired in 2026, so for anything beyond local learning consider Gateway API implementations (e.g. Envoy Gateway, Traefik, Cilium)
- GitOps with Argo CD or Flux, with the CI pipeline updating the image tag
- Run it on EKS inside the [Terraform VPC](../aws-vpc-terraform/) private subnets

---

*Last updated: December 2026*
