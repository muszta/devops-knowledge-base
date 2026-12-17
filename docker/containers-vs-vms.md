# Containers vs Virtual Machines

**Virtual machines (VMs)** and **containers** are both ways to isolate and package workloads, but they work at different levels. A **VM virtualizes hardware** and runs a full guest operating system, while a **container virtualizes the operating system** and shares the host's kernel. Understanding the trade-offs — **isolation, size, startup time, density, and portability** — is fundamental to modern DevOps.

---

## Architecture Comparison

```
        Virtual Machines                         Containers
┌─────────┬─────────┬─────────┐      ┌─────────┬─────────┬─────────┐
│  App A  │  App B  │  App C  │      │  App A  │  App B  │  App C  │
├─────────┼─────────┼─────────┤      ├─────────┼─────────┼─────────┤
│ Bins/   │ Bins/   │ Bins/   │      │ Bins/   │ Bins/   │ Bins/   │
│ Libs    │ Libs    │ Libs    │      │ Libs    │ Libs    │ Libs    │
├─────────┼─────────┼─────────┤      ├─────────┴─────────┴─────────┤
│Guest OS │Guest OS │Guest OS │      │   Container Runtime          │
├─────────┴─────────┴─────────┤      │   (containerd / Docker)      │
│        Hypervisor           │      ├─────────────────────────────┤
├─────────────────────────────┤      │   Host OS (shared kernel)   │
│     Host OS / Hardware      │      ├─────────────────────────────┤
└─────────────────────────────┘      │        Hardware             │
                                     └─────────────────────────────┘
```

---

## Side-by-Side Comparison

| Feature | **Virtual Machine** | **Container** |
|---|---|---|
| Virtualizes | Hardware | Operating system |
| Kernel | Each VM has its own | Shared with host |
| Size | GBs (full OS) | MBs (app + dependencies) |
| Startup time | Tens of seconds to minutes | Milliseconds to seconds |
| Density per host | Tens | Hundreds to thousands |
| Isolation | Strong (hardware-level) | Process-level (weaker by default) |
| Guest OS flexibility | Any OS (Windows on Linux host, etc.) | Must match host kernel (Linux containers need a Linux kernel) |
| Overhead | Higher (each OS uses CPU/RAM) | Minimal |
| Portability | Image formats vary (VMDK, VHD, AMI) | Standard OCI images run anywhere |
| Typical unit of management | Server | Application / process |

---

## How VMs Work

### Hypervisors

| Type | Runs On | Examples | Use Case |
|---|---|---|---|
| **Type 1 (bare metal)** | Directly on hardware | VMware ESXi, Microsoft Hyper-V, KVM, Xen, AWS Nitro | Data centers, cloud providers |
| **Type 2 (hosted)** | On top of a host OS | VirtualBox, VMware Workstation, Parallels | Local development/testing |

- Each VM gets **virtual CPU, memory, disk, and NICs**
- Hardware virtualization extensions (**Intel VT-x, AMD-V**) make this efficient
- EC2 instances are VMs running on the **Nitro** hypervisor (KVM-based)

---

## How Containers Work

Containers are just **Linux processes** with isolation and resource limits applied by the kernel.

### Linux Namespaces (isolation — what a process can *see*)

| Namespace | Isolates |
|---|---|
| **PID** | Process IDs (container sees its own PID 1) |
| **NET** | Network interfaces, IPs, ports, routing |
| **MNT** | Filesystem mount points |
| **UTS** | Hostname and domain name |
| **IPC** | Inter-process communication |
| **USER** | User and group IDs (root in container ≠ root on host) |
| **CGROUP** | View of the cgroup hierarchy |

### Control Groups — cgroups (limits — what a process can *use*)
- Limit and account for **CPU, memory, disk I/O, and PIDs**
- Modern distros use **cgroups v2**
- Exceeding a memory limit triggers the **OOM killer** (exit code 137)

### Union / Overlay Filesystems
- Images are built from **read-only layers** stacked with **OverlayFS**
- Each container gets a thin **writable layer** on top
- Layers are shared between containers → efficient disk use

```bash
# Prove a container is just a process on the host
docker run -d --name web nginx
ps aux | grep nginx          # visible on the host (Linux)
docker inspect --format '{{.State.Pid}}' web
```

> 💡 On **macOS and Windows**, Docker Desktop runs Linux containers inside a lightweight **Linux VM** — because containers need a Linux kernel.

---

## The Container Ecosystem

| Component | Role | Examples |
|---|---|---|
| **OCI Image Spec** | Standard image format | Any OCI-compliant image |
| **OCI Runtime Spec** | Standard for running containers | runc, crun |
| **High-level runtime** | Manages images, lifecycle | containerd, CRI-O |
| **Engine / CLI** | Developer tooling | Docker, Podman, nerdctl |
| **Orchestrator** | Runs containers across many hosts | Kubernetes, ECS, Nomad |

> 💡 Kubernetes removed **dockershim** in v1.24 (2022) — it talks to containerd or CRI-O directly. Images built with Docker still work, because they're OCI images.

---

## Security & Isolation

| Concern | VMs | Containers |
|---|---|---|
| Kernel exploit impact | Contained to one VM | Can compromise the host and all containers |
| Attack surface | Hypervisor (small) | Shared kernel (large syscall surface) |
| Multi-tenant (untrusted code) | Safe default | Needs extra hardening |

### Hardening Containers
- Run as **non-root**; use **user namespaces** / rootless mode
- Drop Linux **capabilities** (`--cap-drop ALL`)
- Apply **seccomp**, **AppArmor**, or **SELinux** profiles
- Use **read-only root filesystems**

### Hybrid: Sandboxed Containers / MicroVMs

| Technology | Approach | Used By |
|---|---|---|
| **gVisor** | User-space kernel intercepts syscalls | Google Cloud Run, GKE Sandbox |
| **Kata Containers** | Each container in a lightweight VM | OpenStack, confidential computing |
| **Firecracker** | MicroVMs that boot in ~125 ms | AWS Lambda, AWS Fargate |

> ⚠️ "Containers are not a security boundary" is an exaggeration, but treat them as **weaker isolation** than VMs. Don't run untrusted multi-tenant code in plain containers.

---

## When to Use Which

### Choose VMs when you need
- Different operating systems or kernels (e.g., Windows + Linux on one host)
- **Strong isolation** for untrusted or multi-tenant workloads
- Legacy or monolithic applications not designed for containers
- Full OS control (custom kernel modules, kernel tuning)

### Choose Containers when you need
- **Microservices** and cloud-native apps
- Fast, consistent **CI/CD** ("build once, run anywhere")
- High density and efficient resource use
- Rapid scaling (autoscaling in seconds)
- Reproducible dev environments

### Common Reality: Both
Most production setups run **containers inside VMs** — e.g., Kubernetes worker nodes are EC2 instances, and pods run on top. VMs provide the isolation boundary; containers provide packaging and density.

---

## Key Exam/Interview Points

- **VMs virtualize hardware**; **containers virtualize the OS** and share the host kernel
- Containers are **smaller** (MBs vs GBs) and **start faster** (seconds vs minutes)
- Container isolation uses **namespaces** (visibility) and **cgroups** (resource limits)
- Image layers use a **union filesystem (OverlayFS)** with a writable top layer per container
- **Type 1 hypervisors** run on bare metal; **Type 2** run on a host OS
- Linux containers require a **Linux kernel** — Docker Desktop on Mac/Windows uses a hidden VM
- VMs provide **stronger isolation**; a kernel exploit in a container can affect the host
- **Firecracker, gVisor, Kata** combine container speed with VM-like isolation
- Exit code **137** = container killed (often OOM from a cgroup memory limit)
- **OCI** standards make images portable across Docker, Podman, containerd, and Kubernetes
- In production, containers usually run **on top of VMs**

---

*Last updated: December 2026*
