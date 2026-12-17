# Networking Basics

**Networking** is the foundation everything in DevOps runs on — cloud VPCs, Kubernetes services, load balancers, and CI runners all depend on it. You need to understand the **OSI and TCP/IP models**, **IP addressing and CIDR**, **TCP vs UDP**, **DNS**, **HTTP/TLS**, **NAT**, **load balancing**, and the **troubleshooting tools** used to debug connectivity.

---

## OSI vs TCP/IP Models

| # | OSI Layer | TCP/IP Layer | Function | Examples |
|---|---|---|---|---|
| 7 | Application | Application | User-facing protocols | HTTP, DNS, SSH, SMTP |
| 6 | Presentation | Application | Encoding, encryption | TLS, JSON, UTF-8 |
| 5 | Session | Application | Session management | Sockets, RPC |
| 4 | Transport | Transport | End-to-end delivery, ports | **TCP, UDP** |
| 3 | Network | Internet | Logical addressing, routing | **IP**, ICMP |
| 2 | Data Link | Link | Frames, MAC addresses | Ethernet, ARP, VLANs |
| 1 | Physical | Link | Bits on the wire | Cables, fiber, Wi-Fi radio |

> 💡 Mnemonic (7→1): **"All People Seem To Need Data Processing."** In practice, "L4 load balancer" means TCP/UDP-level, "L7" means HTTP-level.

---

## IP Addressing

### IPv4
- 32 bits, written as four octets: `192.168.1.10`
- ~4.3 billion addresses — exhausted, hence NAT and private ranges

### Private Ranges (RFC 1918)

| Range | CIDR | Size |
|---|---|---|
| `10.0.0.0 – 10.255.255.255` | `10.0.0.0/8` | 16.7M addresses |
| `172.16.0.0 – 172.31.255.255` | `172.16.0.0/12` | 1M addresses |
| `192.168.0.0 – 192.168.255.255` | `192.168.0.0/16` | 65K addresses |

Other special addresses:
- `127.0.0.1` — loopback (`localhost`)
- `0.0.0.0` — "all interfaces" (when binding) / default route
- `169.254.0.0/16` — link-local (also cloud metadata: `169.254.169.254`)

### IPv6
- 128 bits, hex: `2001:db8::1`
- Loopback `::1`; no NAT needed (huge address space)
- Increasingly common in cloud (AWS charges for public IPv4 since 2024)

---

## CIDR & Subnetting

**CIDR** (Classless Inter-Domain Routing) notation: `IP/prefix` — the prefix is how many bits are the **network** part.

```
Addresses in a subnet = 2^(32 − prefix)
```

| CIDR | Subnet Mask | Total IPs | Typical Use |
|---|---|---|---|
| `/32` | 255.255.255.255 | 1 | Single host (security group rule) |
| `/28` | 255.255.255.240 | 16 | Tiny subnet (AWS minimum) |
| `/24` | 255.255.255.0 | 256 | Common subnet |
| `/20` | 255.255.240.0 | 4,096 | Large subnet |
| `/16` | 255.255.0.0 | 65,536 | VPC (AWS maximum) |
| `/0` | 0.0.0.0 | All | "Anywhere" (`0.0.0.0/0`) |

### Example: Splitting `10.0.0.0/16`
```
10.0.0.0/16   VPC
├── 10.0.1.0/24   public subnet  AZ-a  (10.0.1.0 – 10.0.1.255)
├── 10.0.2.0/24   public subnet  AZ-b
├── 10.0.11.0/24  private subnet AZ-a
└── 10.0.12.0/24  private subnet AZ-b
```

> ⚠️ In a normal subnet the first address (network) and last (broadcast) aren't usable. **AWS reserves 5** IPs per subnet, so a `/24` gives 251 usable hosts.

---

## TCP vs UDP

| Feature | **TCP** | **UDP** |
|---|---|---|
| Connection | Connection-oriented (3-way handshake) | Connectionless |
| Reliability | Guaranteed delivery, ordering, retransmits | Best-effort, no guarantees |
| Speed | Slower (overhead) | Faster, lower latency |
| Flow/congestion control | Yes | No |
| Use cases | HTTP/1.1, HTTP/2, SSH, databases, SMTP | DNS, video/VoIP, gaming, **QUIC/HTTP/3** |

### TCP 3-Way Handshake
```
Client              Server
  │ ── SYN ──────────▶ │
  │ ◀──────── SYN-ACK ─ │
  │ ── ACK ──────────▶ │
  │   connection open   │
```

---

## Common Ports

| Port | Protocol | Service |
|---|---|---|
| 22 | TCP | SSH / SFTP |
| 25 / 587 | TCP | SMTP / SMTP submission |
| 53 | UDP/TCP | DNS |
| 80 | TCP | HTTP |
| 443 | TCP (+UDP for HTTP/3) | HTTPS |
| 3306 | TCP | MySQL / MariaDB |
| 5432 | TCP | PostgreSQL |
| 6379 | TCP | Redis |
| 27017 | TCP | MongoDB |
| 2379–2380 | TCP | etcd |
| 6443 | TCP | Kubernetes API server |
| 9090 | TCP | Prometheus |

> 💡 Ports **0–1023** are "well-known" and need root to bind on Linux; **1024–49151** registered; **49152–65535** ephemeral (client-side).

---

## DNS (Domain Name System)

DNS translates names (`api.example.com`) into IP addresses.

### Resolution Flow
```
Browser → OS cache → Recursive resolver (ISP / 1.1.1.1 / 8.8.8.8)
        → Root server (.) → TLD server (.com) → Authoritative server (example.com)
        → returns IP (cached for TTL seconds)
```

### Record Types

| Record | Purpose | Example |
|---|---|---|
| **A** | Name → IPv4 | `api.example.com → 203.0.113.10` |
| **AAAA** | Name → IPv6 | `api.example.com → 2001:db8::10` |
| **CNAME** | Alias to another name | `www → example.com` |
| **MX** | Mail server | `example.com → mail.example.com` |
| **TXT** | Arbitrary text (SPF, DKIM, domain verification) | `"v=spf1 include:_spf.google.com ~all"` |
| **NS** | Authoritative nameservers for the zone | `ns1.provider.com` |
| **SOA** | Zone metadata | serial, refresh, TTL |
| **PTR** | Reverse lookup (IP → name) | `10.113.0.203.in-addr.arpa` |
| **SRV** | Service location (host + port) | `_sip._tcp.example.com` |

> ⚠️ A **CNAME cannot exist at the zone apex** (`example.com`). Use an A record or a provider "alias" record (Route 53 Alias, Cloudflare CNAME flattening).

> 💡 Lower the **TTL** before a migration so DNS changes propagate quickly; raise it afterwards.

---

## HTTP / HTTPS / TLS

### HTTP Methods

| Method | Purpose | Idempotent |
|---|---|---|
| GET | Read a resource | Yes |
| POST | Create / submit | No |
| PUT | Replace a resource | Yes |
| PATCH | Partially update | No (usually) |
| DELETE | Remove | Yes |

### Status Codes

| Range | Meaning | Common Codes |
|---|---|---|
| **2xx** | Success | 200 OK, 201 Created, 204 No Content |
| **3xx** | Redirect | 301 Moved Permanently, 302 Found, 304 Not Modified |
| **4xx** | Client error | 400 Bad Request, 401 Unauthorized, 403 Forbidden, 404 Not Found, 429 Too Many Requests |
| **5xx** | Server error | 500 Internal Error, 502 Bad Gateway, 503 Unavailable, 504 Gateway Timeout |

> 💡 **502/504** from a load balancer usually mean the **backend** is down, crashing, or too slow — not the LB itself.

### Versions
- **HTTP/1.1** — text-based, one request per connection at a time
- **HTTP/2** — binary, multiplexed streams over one TCP connection
- **HTTP/3** — runs over **QUIC (UDP)**, faster handshakes, no TCP head-of-line blocking

### TLS
- **HTTPS = HTTP over TLS** — encryption, integrity, and server authentication
- Use **TLS 1.2 minimum, TLS 1.3 preferred** (SSL and TLS 1.0/1.1 are deprecated)
- Certificates are issued by a **CA**; the client validates the chain of trust
- Free automated certs: **Let's Encrypt** (ACME protocol, cert-manager in Kubernetes)
- **mTLS** — both client and server present certificates (common in service meshes)

---

## NAT (Network Address Translation)

NAT rewrites IP addresses so many private hosts can share public IPs.

| Type | Description | Example |
|---|---|---|
| **SNAT / PAT** | Many private IPs → one public IP (outbound) | Home router, AWS NAT Gateway |
| **DNAT / Port forwarding** | Public IP:port → private host | Exposing a server behind a router |
| **1:1 NAT** | One public IP ↔ one private IP | AWS Elastic IP on an instance |

> 💡 In AWS, private subnets reach the internet **outbound only** through a **NAT Gateway**; inbound connections from the internet are not possible.

---

## Load Balancing

| Type | Layer | Routes By | Examples |
|---|---|---|---|
| **L4** | Transport | IP + port | AWS NLB, HAProxy (TCP mode) |
| **L7** | Application | Host, path, headers, cookies | AWS ALB, NGINX, Envoy, Traefik |

### Algorithms
- **Round robin** — rotate through backends
- **Least connections** — send to backend with fewest active connections
- **IP hash / sticky sessions** — same client → same backend
- **Weighted** — proportionally (useful for canary releases)

Load balancers perform **health checks** and remove unhealthy targets automatically.

---

## Troubleshooting Tools

```bash
ip a                         # interfaces and IPs (replaces ifconfig)
ip r                         # routing table
ping -c 4 8.8.8.8            # ICMP reachability
traceroute example.com       # path hops (mtr for continuous)
dig example.com A +short     # DNS lookup
dig @1.1.1.1 example.com     # query a specific resolver
nslookup example.com
curl -v https://example.com  # full HTTP request/response + TLS info
curl -I https://example.com  # headers only
nc -zv db.internal 5432      # test if a TCP port is open
ss -tulpn                    # listening ports + processes (replaces netstat)
openssl s_client -connect example.com:443   # inspect TLS cert
tcpdump -i eth0 port 443     # capture packets
```

### Systematic Debugging Order
1. **DNS** — does the name resolve? (`dig`)
2. **Routing / reachability** — can I reach the IP? (`ping`, `traceroute`)
3. **Port** — is the port open? (`nc -zv`, check firewall / security group)
4. **Service** — is the app listening? (`ss -tulpn` on the server)
5. **Application** — what does it return? (`curl -v`, app logs)

> ⚠️ Many clouds block ICMP by default — a failed `ping` doesn't necessarily mean the host is down. Test the actual port.

---

## Key Exam/Interview Points

- OSI has **7 layers**, TCP/IP has **4**; TCP/UDP are **L4**, IP is **L3**, HTTP is **L7**
- RFC 1918 private ranges: **10/8, 172.16/12, 192.168/16**
- Hosts in a subnet = **2^(32 − prefix)**; `/24` = 256, `/16` = 65,536
- **TCP** is reliable and connection-oriented (3-way handshake); **UDP** is fast and connectionless
- **DNS uses port 53** (UDP, TCP for large responses/zone transfers)
- **A** = IPv4, **AAAA** = IPv6, **CNAME** = alias (not at the apex)
- **HTTP/3 uses QUIC over UDP**
- **401** = not authenticated, **403** = authenticated but not allowed
- **502/504** at the LB usually point to backend problems
- **NAT Gateway** gives private subnets outbound-only internet access
- **L4 LB** routes by IP/port; **L7 LB** routes by HTTP content
- Debug in order: DNS → routing → port → service → application

---

*Last updated: December 2026*
