# AWS Elastic Load Balancing (ELB) & Auto Scaling

**Elastic Load Balancing (ELB)** distributes incoming traffic across multiple targets (EC2 instances, containers, IPs, Lambda functions) in one or more Availability Zones. Combined with **Auto Scaling Groups (ASG)**, it is the standard pattern for building **highly available, self-healing, elastic** applications on AWS.

---

## Why Use a Load Balancer?

- **Single entry point** (one DNS name) in front of many backends
- **Health checks** — traffic only goes to healthy targets
- **High availability** — spreads traffic across multiple AZs
- **TLS termination** — offload HTTPS from your instances
- **Decoupling** — backends can scale in/out without clients noticing
- **Security** — instances can live in private subnets; only the LB is public

---

## The ELB Family

| Feature | **ALB** (Application) | **NLB** (Network) | **GWLB** (Gateway) | **CLB** (Classic) |
|---|---|---|---|---|
| OSI Layer | 7 (HTTP/HTTPS, gRPC) | 4 (TCP, UDP, TLS) | 3 (IP packets) | 4 & 7 (legacy) |
| Routing | Path, host, header, query, method, source IP | Port-based | Transparent (GENEVE, port 6081) | Basic |
| Target types | Instance, IP, Lambda | Instance, IP, ALB | Instance, IP (appliances) | Instance only |
| Static IP | ❌ (DNS name only) | ✅ One Elastic IP per AZ | ❌ | ❌ |
| Latency | ~ms | Ultra-low (~100 µs) | Low | — |
| Preserves client IP | Via `X-Forwarded-For` header | ✅ Natively (instance/IP targets) | ✅ | Via header / Proxy Protocol |
| Security groups | ✅ | ✅ (supported since 2023) | ❌ | ✅ |
| WebSockets / HTTP/2 | ✅ | Passthrough (TCP) | — | ❌ |
| Typical use | Web apps, APIs, microservices, containers | Gaming, IoT, VoIP, extreme throughput, PrivateLink | Firewalls, IDS/IPS, deep packet inspection | Legacy — migrate away |

> 💡 Need a **static IP + Layer 7 routing**? Put an **NLB in front of an ALB** (ALB as NLB target type), or use **AWS Global Accelerator** in front of the ALB.

> ⚠️ **CLB** is previous-generation. AWS is retiring it in favour of ALB/NLB — never choose it for new designs.

---

## Core Building Blocks

```
Client ──► DNS (Route 53 alias) ──► Load Balancer
                                       │
                                  ┌────┴─────┐
                                  │ Listener │  (protocol + port, e.g. HTTPS:443)
                                  └────┬─────┘
                                       │ Rules (conditions → actions)
                         ┌─────────────┼─────────────┐
                         ▼             ▼             ▼
                   Target Group   Target Group   Fixed response /
                   (web, :80)     (api, :8080)   redirect
                     │   │           │   │
                    EC2 EC2        ECS  ECS
```

### Listeners
- A **listener** checks for connection requests on a **protocol + port**
- ALB listeners: `HTTP`, `HTTPS`
- NLB listeners: `TCP`, `UDP`, `TCP_UDP`, `TLS`
- Each listener has a **default action** plus optional **rules** (ALB only)

### Target Groups
- A logical group of targets that receive traffic on a given protocol/port
- Health checks are configured **per target group**
- One target can be in multiple target groups (e.g. different ports)

| Target Type | Description |
|---|---|
| `instance` | EC2 instance IDs (traffic to primary ENI private IP) |
| `ip` | Private IPs — ECS awsvpc tasks, on-prem servers via VPN/Direct Connect, peered VPCs |
| `lambda` | A single Lambda function (ALB only) |
| `alb` | An ALB as target of an NLB |

---

## Health Checks

The LB periodically probes each target and only routes to **healthy** ones.

| Setting | Description | Typical Default (ALB) |
|---|---|---|
| Protocol / Port / Path | e.g. `HTTP` on `traffic-port`, path `/health` | `/` |
| Interval | Time between checks | 30 s |
| Timeout | Wait for response | 5 s |
| Healthy threshold | Consecutive successes to mark healthy | 5 |
| Unhealthy threshold | Consecutive failures to mark unhealthy | 2 |
| Success codes | HTTP codes counted as healthy | `200` (can be `200-399`) |

> 💡 Use a dedicated **`/health`** endpoint that checks app dependencies lightly. Don't make it hit the database heavily — a DB blip could mark the whole fleet unhealthy.

> ⚠️ If **all** targets are unhealthy, ALB **fails open** and routes to all of them anyway.

---

## ALB Routing Rules

Rules are evaluated in **priority order** (lowest number first); the first match wins.

### Conditions
| Condition | Example |
|---|---|
| `host-header` | `api.example.com`, `*.example.com` |
| `path-pattern` | `/api/*`, `/images/*` |
| `http-header` | `User-Agent: *Mobile*` |
| `http-request-method` | `POST`, `GET` |
| `query-string` | `?version=v2` |
| `source-ip` | `10.0.0.0/16` |

### Actions
| Action | Description |
|---|---|
| `forward` | Send to one or more target groups — supports **weighted** forwarding (e.g. 90/10 canary) |
| `redirect` | e.g. HTTP → HTTPS (`301`) |
| `fixed-response` | Return static content / status (maintenance page, 404) |
| `authenticate-oidc` / `authenticate-cognito` | Authenticate users before forwarding |

```bash
# HTTP → HTTPS redirect on port 80 listener
aws elbv2 create-listener --load-balancer-arn $ALB_ARN \
  --protocol HTTP --port 80 \
  --default-actions 'Type=redirect,RedirectConfig={Protocol=HTTPS,Port=443,StatusCode=HTTP_301}'

# Route /api/* to the API target group
aws elbv2 create-rule --listener-arn $HTTPS_LISTENER_ARN --priority 10 \
  --conditions Field=path-pattern,Values='/api/*' \
  --actions Type=forward,TargetGroupArn=$API_TG_ARN
```

---

## Sticky Sessions (Session Affinity)

Routes a client to the **same target** for the duration of a session.

| Type | Cookie | Notes |
|---|---|---|
| **Duration-based** | `AWSALB` (LB-generated) | Expiry from 1 s to 7 days |
| **Application-based** | Your app's cookie (e.g. `JSESSIONID`) + `AWSALBAPP` | App controls the session lifetime |
| **NLB** | — | Source-IP based stickiness |

> ⚠️ Stickiness causes **uneven load** and loses sessions when an instance dies. Prefer **stateless apps** with sessions in ElastiCache/DynamoDB.

---

## Cross-Zone Load Balancing

```
Cross-zone OFF                       Cross-zone ON
AZ-a (2 instances)  AZ-b (8)         AZ-a (2)   AZ-b (8)
 50% → 25% each     50% → 6.25%      10% each across all 10 instances
```

| LB | Default | Cost of inter-AZ data |
|---|---|---|
| **ALB** | Always on (can be disabled per target group) | Free |
| **NLB** | Off | Charged when enabled |
| **GWLB** | Off | Charged when enabled |
| **CLB** | Off via API/CLI, on via console | Free |

---

## TLS / HTTPS, ACM & SNI

- **TLS termination** at the LB: client ↔ LB is encrypted; LB ↔ target can be HTTP or re-encrypted HTTPS
- Certificates come from **AWS Certificate Manager (ACM)** — free public certs with **automatic renewal** (or imported certs)
- **Security policies** define allowed TLS versions/ciphers — prefer `ELBSecurityPolicy-TLS13-1-2-2021-06` or newer; post-quantum (PQ) hybrid policies are available for TLS 1.3
- **SNI (Server Name Indication)** lets one HTTPS listener serve **multiple certificates/domains** — the LB picks the cert by the hostname in the TLS ClientHello
- SNI supported on **ALB, NLB (TLS listener)**; **not** on CLB (one cert per CLB)
- **mTLS** (mutual TLS) is supported on ALB with a trust store (verify or passthrough mode)

> 💡 ACM certificates for an ALB/NLB must be in the **same region** as the load balancer. For CloudFront, certs must be in **us-east-1**.

> 💡 Need end-to-end encryption with **no termination** at the LB? Use an **NLB TCP listener on 443** (passthrough) — the target holds the certificate.

---

## Connection Draining / Deregistration Delay

- When a target is deregistered (scale-in, deploy, unhealthy), the LB **stops sending new requests** but lets **in-flight requests complete**
- Called **Connection Draining** on CLB, **Deregistration Delay** on ALB/NLB
- Range 0–3600 s; **default 300 s**
- Lower it (e.g. 30 s) for short-lived requests to speed up deployments; raise it for long uploads/websockets

### Other Useful Settings
| Setting | Purpose |
|---|---|
| **Idle timeout** (ALB, default 60 s) | Close idle connections — raise for long-polling |
| **Slow start** (ALB) | Ramp traffic gradually to new targets (30–900 s) |
| **Access logs** | Per-request logs delivered to S3 |
| **Deletion protection** | Prevent accidental LB deletion |
| **WAF integration** | Attach AWS WAF web ACL to ALB for L7 protection |

---

## Auto Scaling Groups (ASG)

An **ASG** maintains a fleet of EC2 instances between **min** and **max**, replacing unhealthy ones and scaling with demand.

### Key Components
| Component | Description |
|---|---|
| **Launch Template** | AMI, instance type, SG, key pair, user data, IAM role (versioned; replaces Launch Configurations) |
| **Capacity** | `min` ≤ `desired` ≤ `max` |
| **Subnets / AZs** | Spread across multiple AZs for HA; ASG rebalances across AZs |
| **Mixed instances policy** | Combine On-Demand + Spot and multiple instance types |
| **Health checks** | EC2 status checks (default) and optionally **ELB health checks** |
| **Lifecycle hooks** | Pause instances in `Pending:Wait` / `Terminating:Wait` for custom actions |
| **Warm pools** | Pre-initialized stopped instances for faster scale-out |

### Integrating ASG with a Load Balancer
1. Attach the ASG to one or more **target groups**
2. New instances are **automatically registered**; terminated ones are **deregistered** (with draining)
3. Enable **ELB health check type** so the ASG replaces instances the LB considers unhealthy
4. Set a **health check grace period** so booting instances aren't killed prematurely

```bash
aws autoscaling create-auto-scaling-group \
  --auto-scaling-group-name web-asg \
  --launch-template LaunchTemplateName=web-lt,Version='$Latest' \
  --min-size 2 --desired-capacity 2 --max-size 10 \
  --vpc-zone-identifier "subnet-aaa,subnet-bbb,subnet-ccc" \
  --target-group-arns $WEB_TG_ARN \
  --health-check-type ELB --health-check-grace-period 120
```

> ⚠️ With the default **EC2** health check type, an instance whose app has crashed (but OS is fine) stays "healthy" in the ASG. Always use **ELB** health checks behind a load balancer.

### Scaling Policies

| Policy | How it works | Example |
|---|---|---|
| **Target Tracking** | Keeps a metric near a target; creates alarms for you | Avg CPU = 50%, or `ALBRequestCountPerTarget` = 1000 |
| **Step Scaling** | Scale by different amounts depending on alarm breach size | CPU > 70% → +2, CPU > 90% → +4 |
| **Simple Scaling** | One adjustment per alarm, then waits for cooldown (legacy) | CPU > 80% → +1 |
| **Scheduled** | Change capacity at fixed times | Weekdays 08:00 → min 6 |
| **Predictive** | ML forecast from 14 days of history; scales ahead of demand | Daily traffic patterns |

```bash
aws autoscaling put-scaling-policy --auto-scaling-group-name web-asg \
  --policy-name cpu50 --policy-type TargetTrackingScaling \
  --target-tracking-configuration '{
    "PredefinedMetricSpecification": {"PredefinedMetricType": "ASGAverageCPUUtilization"},
    "TargetValue": 50.0
  }'
```

### Scaling Behaviour Details
- **Default cooldown** (simple scaling): 300 s; target tracking/step use **instance warmup** instead
- **Termination policy** (default): pick the AZ with most instances → oldest launch template → closest to next billing hour
- **Instance refresh** — rolling replacement of instances to roll out a new launch template version (with min healthy %, checkpoints and auto-rollback)
- **Scale-in protection** — mark specific instances so they aren't terminated

> 💡 `ALBRequestCountPerTarget` is often a better scaling metric than CPU for web tiers — it reflects actual load per instance.

---

## Common Architecture

```
Route 53 (alias) ──► ALB (public subnets, 3 AZs, HTTPS:443 w/ ACM cert, WAF)
                        │
                        ▼
                 Target Group (HTTP:8080, /health)
                        │
           ASG: min 2 / desired 3 / max 12 (private subnets, 3 AZs)
           Target tracking: ALBRequestCountPerTarget = 1000
```

Security groups: ALB SG allows `443` from `0.0.0.0/0`; instance SG allows `8080` **only from the ALB SG**.

---

## Key Exam/Interview Points

- **ALB = Layer 7** (path/host/header routing, Lambda targets, WAF, OIDC auth); **NLB = Layer 4** (static IP per AZ, ultra-low latency, millions of RPS)
- **GWLB** = Layer 3, uses **GENEVE on port 6081**, for inline third-party appliances
- Need **static IPs** for whitelisting → **NLB** (Elastic IPs) or **Global Accelerator**
- ALB passes the client IP in **`X-Forwarded-For`**; NLB preserves the source IP natively
- **SNI** enables multiple TLS certificates on one listener (ALB/NLB, not CLB)
- ACM certs are **free and auto-renew**; must be in the LB's region
- **Cross-zone LB**: always on and free for ALB; off by default and charged on NLB/GWLB
- **Deregistration delay** default is **300 s** — lower it for faster deploys
- Sticky sessions use the **`AWSALB`** cookie (duration-based) — prefer stateless apps
- Use **ELB health check type** on the ASG so app-level failures trigger replacement
- **Target tracking** is the simplest and most recommended scaling policy
- Weighted target groups on ALB enable **blue/green and canary** deployments
- Instances behind the LB should accept traffic **only from the LB's security group**

---

*Last updated: December 2026*
