# Kubernetes Ingress & Gateway API

**Ingress** is the Kubernetes API object for managing **external HTTP/HTTPS access** to Services in a cluster. A single entry point (one load balancer) can route traffic to many Services based on **hostnames and URL paths**, and terminate **TLS**. An Ingress resource does nothing on its own — it needs an **ingress controller** to implement it. The newer **Gateway API** is the official successor, offering a more expressive, role-oriented model.

---

## Why Ingress?

| Approach | Downside |
|---|---|
| `NodePort` per service | Awkward ports (30000–32767), no TLS/host routing |
| `LoadBalancer` per service | One cloud LB per service → expensive, many IPs/DNS names |
| **Ingress** | One LB, L7 routing by host/path, centralized TLS |

```
                  ┌──────────────────────┐
Internet ──► LB ─►│  Ingress Controller  │──► /api   → api-svc
                  │ (reads Ingress rules) │──► /      → web-svc
                  └──────────────────────┘──► shop.example.com → shop-svc
```

---

## Ingress Resource

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: main
  namespace: prod
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
spec:
  ingressClassName: nginx          # which controller handles this Ingress
  tls:
    - hosts: [app.example.com]
      secretName: app-example-tls  # cert-manager fills this Secret
  rules:
    - host: app.example.com
      http:
        paths:
          - path: /api
            pathType: Prefix
            backend:
              service:
                name: api
                port: { number: 80 }
          - path: /
            pathType: Prefix
            backend:
              service:
                name: web
                port: { number: 80 }
  defaultBackend:                  # optional catch-all
    service:
      name: not-found
      port: { number: 80 }
```

### Path Types

| pathType | Matching |
|---|---|
| **Exact** | Must match the path exactly (`/api` ≠ `/api/`) |
| **Prefix** | Matches by path element prefix (`/api` matches `/api`, `/api/v1`, not `/apiv2`) |
| **ImplementationSpecific** | Up to the controller (e.g. regex in some controllers) |

### Routing Types
- **Path-based (fanout)** — one host, different paths → different Services
- **Host-based (virtual hosting)** — different hostnames → different Services
- **Wildcard hosts** — `*.example.com` matches one DNS label

### IngressClass
- `ingressClassName` selects which controller processes the Ingress
- Multiple controllers can coexist (e.g. internal vs. public)
- Mark one class as default with annotation `ingressclass.kubernetes.io/is-default-class: "true"`

> ⚠️ Advanced features (rewrites, rate limiting, auth, timeouts, canary) are **not** in the Ingress spec — they are set via **controller-specific annotations**, which makes Ingress manifests non-portable. This is a key reason Gateway API exists.

---

## Ingress Controllers

| Controller | Notes |
|---|---|
| **ingress-nginx** | Community controller (kubernetes/ingress-nginx); historically the most widely used — see retirement note below |
| **F5 NGINX Ingress Controller** | Separate project maintained by F5/NGINX (`nginxinc/kubernetes-ingress`); different annotations |
| **AWS Load Balancer Controller** | Provisions **ALB** for Ingress and **NLB** for Service type LoadBalancer; also supports Gateway API |
| **Traefik** | Popular, dynamic config, supports Ingress, its own CRDs and Gateway API |
| **HAProxy, Kong, Contour, Emissary** | Other proxy-based options |
| **Istio / Cilium / Envoy Gateway** | Service mesh / CNI / Envoy-based options, strong Gateway API support |
| **GKE / AKS built-in** | GCE Ingress, Application Gateway for Containers |

### ingress-nginx Retirement Status

- In **November 2025**, Kubernetes SIG Network and the Security Response Committee announced the **retirement of the community ingress-nginx project**, citing a lack of maintainers and accumulated technical debt
- Best-effort maintenance continued until **March 2026**; after that, no further releases, bug fixes, or security patches are planned
- Existing installations **continue to run** — but run unpatched, which is a growing security risk for an internet-facing component
- Recommended paths: migrate to **Gateway API** with a conformant implementation, or to another maintained Ingress controller
- This does **not** affect the separately maintained F5 NGINX Ingress Controller

> 💡 Check the official Kubernetes blog and the project repo for the current status before planning a migration — and audit which controller you actually run (`kubectl get ingressclass`).

### AWS Load Balancer Controller

```yaml
metadata:
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing   # or internal
    alb.ingress.kubernetes.io/target-type: ip           # route directly to Pod IPs
    alb.ingress.kubernetes.io/certificate-arn: arn:aws:acm:eu-central-1:123456789012:certificate/abc
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP":80},{"HTTPS":443}]'
    alb.ingress.kubernetes.io/ssl-redirect: "443"
    alb.ingress.kubernetes.io/group.name: shared-alb    # share one ALB across Ingresses
spec:
  ingressClassName: alb
```

- Installed via Helm; needs IAM permissions (IRSA or **EKS Pod Identity**)
- `target-type: ip` requires the AWS VPC CNI (Pods have VPC IPs); `instance` routes via NodePort
- TLS typically terminated at the ALB using **ACM** certificates (no cert-manager needed)
- **IngressGroups** (`group.name`) let multiple Ingress objects share one ALB → lower cost
- Integrates with **AWS WAF** and **Shield** via annotations
- EKS Auto Mode includes built-in load balancing capability

---

## TLS with cert-manager

**cert-manager** automates issuing and renewing TLS certificates (Let's Encrypt via ACME, private CAs, Vault, AWS Private CA).

```bash
helm install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --namespace cert-manager --create-namespace --set crds.enabled=true
```

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: ops@example.com
    privateKeySecretRef:
      name: letsencrypt-prod-account
    solvers:
      - http01:
          ingress:
            ingressClassName: nginx
```

| Concept | Description |
|---|---|
| **Issuer / ClusterIssuer** | Namespaced / cluster-wide certificate authority config |
| **Certificate** | Desired cert; cert-manager stores the result in a TLS Secret |
| **HTTP-01 challenge** | Proves domain control via a temporary HTTP path |
| **DNS-01 challenge** | Proves control via a DNS TXT record; required for **wildcard** certs |

- Annotating an Ingress with `cert-manager.io/cluster-issuer` auto-creates the Certificate
- Certificates renew automatically before expiry (Let's Encrypt certs are short-lived)

> 💡 Test against the Let's Encrypt **staging** endpoint first — production has strict rate limits.

---

## Gateway API (the Successor)

**Gateway API** is a family of CRDs (`gateway.networking.k8s.io`) that is GA (v1) and is the recommended direction for new cluster ingress and mesh traffic.

### Role-Oriented Model

| Resource | Owner | Purpose |
|---|---|---|
| **GatewayClass** | Infrastructure provider | Defines a type of gateway / controller (like IngressClass) |
| **Gateway** | Cluster operator | An actual load balancer instance: listeners, ports, TLS |
| **HTTPRoute** | App developer | Routing rules attaching to a Gateway |
| **GRPCRoute, TLSRoute, TCPRoute, UDPRoute** | App developer | Other protocols (maturity varies by type) |
| **ReferenceGrant** | Namespace owner | Allows cross-namespace references safely |

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: public
  namespace: infra
spec:
  gatewayClassName: envoy-gateway
  listeners:
    - name: https
      protocol: HTTPS
      port: 443
      hostname: "*.example.com"
      tls:
        certificateRefs:
          - name: wildcard-example-tls
      allowedRoutes:
        namespaces: { from: All }
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: api
  namespace: prod
spec:
  parentRefs:
    - name: public
      namespace: infra
  hostnames: ["app.example.com"]
  rules:
    - matches:
        - path: { type: PathPrefix, value: /api }
          headers:
            - name: x-canary
              value: "true"
      backendRefs:
        - name: api-v2
          port: 80
    - matches:
        - path: { type: PathPrefix, value: /api }
      backendRefs:              # weighted traffic split (canary)
        - name: api-v1
          port: 80
          weight: 90
        - name: api-v2
          port: 80
          weight: 10
```

### Ingress vs. Gateway API

| Feature | Ingress | Gateway API |
|---|---|---|
| Protocols | HTTP/HTTPS | HTTP, gRPC, TLS, TCP, UDP |
| Header matching, traffic splitting, redirects, rewrites | Annotations (non-portable) | **Built into the spec** |
| Role separation | Single object | Infra / operator / developer split |
| Cross-namespace routing | Limited | Supported with ReferenceGrant |
| Portability | Low | High (conformance tests) |
| Status | Stable, feature-frozen | Actively developed successor |

> 💡 **ingress2gateway** is a migration tool that converts Ingress resources (including some controller annotations) into Gateway API resources.

> ⚠️ Gateway API CRDs are **not** installed by default in most clusters — install the standard channel CRDs (or let your controller/cloud provider do it).

---

## Troubleshooting

```bash
kubectl get ingress -A                      # ADDRESS column empty = controller not reconciling
kubectl describe ingress main -n prod       # events, backend errors
kubectl get ingressclass
kubectl logs -n ingress-nginx deploy/ingress-nginx-controller
kubectl get gateway,httproute -A            # check Accepted / Programmed conditions
kubectl get certificate,certificaterequest,challenge -A   # cert-manager status
```

Common issues: wrong `ingressClassName`, Service selector matches no Pods (503), wrong `targetPort`, DNS not pointing to the LB, HTTP-01 challenge blocked by a forced HTTPS redirect or firewall.

---

## Key Exam/Interview Points

- An **Ingress** needs an **ingress controller**; the resource alone does nothing
- Ingress provides **L7 host- and path-based routing** and TLS termination behind a single load balancer
- `pathType` can be **Exact**, **Prefix**, or **ImplementationSpecific**
- Controller-specific features live in **annotations**, making Ingress non-portable
- **AWS Load Balancer Controller** creates **ALBs** for Ingress and **NLBs** for LoadBalancer Services; use IngressGroups to share an ALB
- **cert-manager** automates certs; **DNS-01** is required for wildcard certificates
- The community **ingress-nginx** project was announced as retired (maintenance ended March 2026) — plan migrations
- **Gateway API** (GatewayClass → Gateway → HTTPRoute) is the successor, with native traffic splitting, header matching, and role separation
- The Ingress API is stable but **feature-frozen**; new features go into Gateway API

---

*Last updated: December 2026*
