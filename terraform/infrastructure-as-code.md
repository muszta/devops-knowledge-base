# Infrastructure as Code & Terraform Basics

**Infrastructure as Code (IaC)** means defining servers, networks, databases, and other infrastructure in **version-controlled text files** instead of clicking through consoles. **Terraform** (by HashiCorp) is the most widely used IaC tool: you describe the **desired state** in **HCL** (HashiCorp Configuration Language), and Terraform figures out how to create, update, or delete real resources to match it — across AWS, Azure, GCP, Kubernetes, and hundreds of other platforms.

---

## Why Infrastructure as Code?

| Benefit | Description |
|---|---|
| **Repeatability** | Spin up identical dev/staging/prod environments from the same code |
| **Version control** | Every change is a Git commit — reviewable, auditable, revertible |
| **Automation** | Run in CI/CD pipelines; no manual console clicks |
| **Documentation** | The code *is* the documentation of what exists |
| **Drift detection** | Compare real infrastructure to the code and spot manual changes |
| **Speed & scale** | Create hundreds of resources in minutes |

> 💡 "ClickOps" (manual console changes) is the opposite of IaC — it's fast once, but impossible to reproduce reliably.

---

## Declarative vs Imperative

| | Declarative | Imperative |
|---|---|---|
| **You describe** | *What* the end state should be | *How* to get there, step by step |
| **Example** | "There should be 3 EC2 instances" | "Run `create-instance` 3 times" |
| **Re-running** | Idempotent — no change if state already matches | May create duplicates |
| **Tools** | Terraform, OpenTofu, CloudFormation, Kubernetes YAML | Bash + AWS CLI, SDK scripts |

- Terraform is **declarative**: if you change `count = 3` to `count = 5`, it creates only 2 more
- **Idempotency** — applying the same config twice yields the same result

---

## Terraform vs Other Tools

| Tool | Type | Language | Cloud Support | State |
|---|---|---|---|---|
| **Terraform** | Provisioning, declarative | HCL | Multi-cloud (3,000+ providers) | State file (local/remote) |
| **OpenTofu** | Provisioning, declarative | HCL | Multi-cloud (same providers) | State file (supports client-side encryption) |
| **CloudFormation** | Provisioning, declarative | YAML/JSON | AWS only | Managed by AWS (stacks) |
| **AWS CDK** | Provisioning | TypeScript, Python, etc. | AWS only (synthesizes CloudFormation) | CloudFormation stacks |
| **Pulumi** | Provisioning | TypeScript, Python, Go, C# | Multi-cloud | Pulumi Cloud or self-managed backend |
| **Ansible** | Configuration management (mostly) | YAML playbooks | Multi-cloud, servers | Stateless (agentless, SSH) |

### Key Distinctions
- **Provisioning vs configuration management** — Terraform creates infrastructure (VPCs, VMs); Ansible configures what runs on it (packages, files, services). They're often used together.
- **OpenTofu** is the open-source (MPL 2.0, Linux Foundation) fork of Terraform created after HashiCorp switched Terraform to the **BSL** license in 2023. It's largely drop-in compatible (`tofu` CLI instead of `terraform`).
- **HashiCorp is now part of IBM** (acquisition completed 2025); Terraform remains BSL-licensed.

> 💡 Interview tip: "Why Terraform over CloudFormation?" → multi-cloud, huge provider ecosystem, readable `plan` output, modules registry. "Why CloudFormation?" → AWS-native, no state file to manage, day-one support for new AWS services.

---

## Core Workflow

```
Write (.tf files) → init → plan → apply → (destroy)
```

| Command | What it does |
|---|---|
| `terraform init` | Downloads providers and modules, configures the backend, creates `.terraform.lock.hcl` |
| `terraform fmt` | Formats code to the canonical style |
| `terraform validate` | Checks syntax and internal consistency (no API calls) |
| `terraform plan` | Shows what will be created (`+`), changed (`~`), destroyed (`-`), or replaced (`-/+`) |
| `terraform apply` | Executes the changes (prompts for confirmation unless `-auto-approve`) |
| `terraform destroy` | Deletes all resources managed by the configuration |
| `terraform output` | Prints output values |
| `terraform console` | Interactive REPL to test expressions |

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan -out=tfplan        # save the plan
terraform apply tfplan            # apply exactly what was reviewed
terraform destroy
```

> ⚠️ In CI/CD, always **save the plan** (`-out`) and apply that exact file. Otherwise reality could change between `plan` and `apply`.

---

## HCL Basics

### File Layout (convention)

| File | Contents |
|---|---|
| `main.tf` | Resources and module calls |
| `variables.tf` | Input variable declarations |
| `outputs.tf` | Output values |
| `providers.tf` / `versions.tf` | `terraform` block, providers, versions |
| `terraform.tfvars` | Variable values (auto-loaded) |

Terraform loads **all `.tf` files in a directory** together — file names are just for humans.

### Resources
The core building block — one real infrastructure object.

```hcl
resource "aws_instance" "web" {
  ami           = "ami-0abcdef1234567890"
  instance_type = var.instance_type

  tags = {
    Name = "web-server"
  }
}
```

- Syntax: `resource "<TYPE>" "<LOCAL_NAME>"`
- Reference elsewhere as `aws_instance.web.id`, `aws_instance.web.public_ip`
- References create **implicit dependencies**; use `depends_on` only for hidden dependencies

### Variables (Inputs)

```hcl
variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"

  validation {
    condition     = can(regex("^t3\\.", var.instance_type))
    error_message = "Only t3 instance types are allowed."
  }
}

variable "db_password" {
  type      = string
  sensitive = true   # hidden in plan/apply output
}
```

**Variable precedence** (lowest → highest):
1. `default` in the variable block
2. Environment variables `TF_VAR_name`
3. `terraform.tfvars` / `terraform.tfvars.json`
4. `*.auto.tfvars` (alphabetical order)
5. `-var-file=...` and `-var=...` on the command line (in order given)

Types: `string`, `number`, `bool`, `list(...)`, `set(...)`, `map(...)`, `object({...})`, `tuple([...])`, `any`.

### Outputs

```hcl
output "web_public_ip" {
  description = "Public IP of the web server"
  value       = aws_instance.web.public_ip
}
```

Used to display values after apply and to pass data **out of modules**.

### Locals
Named expressions to avoid repetition — not settable from outside.

```hcl
locals {
  name_prefix = "${var.project}-${var.environment}"
  common_tags = {
    Project     = var.project
    Environment = var.environment
  }
}

# usage: local.name_prefix
```

### Data Sources
Read existing information **without managing it**.

```hcl
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

resource "aws_instance" "web" {
  ami           = data.aws_ami.ubuntu.id
  instance_type = "t3.micro"
}
```

### Expressions & Functions

```hcl
# String interpolation
name = "${local.name_prefix}-web"

# Conditional
instance_type = var.environment == "prod" ? "m7i.large" : "t3.micro"

# for expression
upper_names = [for n in var.names : upper(n)]
name_map    = { for u in var.users : u.name => u.role }

# Splat
instance_ids = aws_instance.web[*].id

# Common functions
cidrsubnet("10.0.0.0/16", 8, 1)   # "10.0.1.0/24"
merge(local.common_tags, { Name = "web" })
lookup(var.amis, var.region, "ami-default")
length(var.subnets)
```

> 💡 Use `terraform console` to experiment with functions and expressions.

---

## count vs for_each

```hcl
# count — N identical-ish copies, indexed by number
resource "aws_instance" "worker" {
  count         = 3
  ami           = data.aws_ami.ubuntu.id
  instance_type = "t3.micro"
  tags          = { Name = "worker-${count.index}" }
}

# for_each — one instance per map key / set element
resource "aws_s3_bucket" "this" {
  for_each = toset(["logs", "assets", "backups"])
  bucket   = "myapp-${each.key}"
}
```

| | `count` | `for_each` |
|---|---|---|
| **Addressed by** | Index: `worker[0]` | Key: `this["logs"]` |
| **Removing a middle item** | ⚠️ Shifts indexes → resources get destroyed/recreated | Only that item is removed |
| **Best for** | Conditional creation (`count = var.enabled ? 1 : 0`) or truly identical copies | Distinct named resources |

> ⚠️ Prefer `for_each` for collections. Removing item 0 from a `count` list can recreate every resource after it.

**Dynamic blocks** generate repeated nested blocks:

```hcl
dynamic "ingress" {
  for_each = var.ingress_ports
  content {
    from_port   = ingress.value
    to_port     = ingress.value
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
```

---

## Lifecycle Meta-Argument

```hcl
resource "aws_instance" "web" {
  # ...
  lifecycle {
    create_before_destroy = true
    prevent_destroy       = true
    ignore_changes        = [tags["LastModifiedBy"], ami]
    replace_triggered_by  = [aws_launch_template.web.latest_version]

    precondition {
      condition     = data.aws_ami.ubuntu.architecture == "x86_64"
      error_message = "AMI must be x86_64."
    }
  }
}
```

| Setting | Effect |
|---|---|
| `create_before_destroy` | Create replacement first, then delete old (reduces downtime) |
| `prevent_destroy` | Plan fails if the resource would be destroyed (protects databases, buckets) |
| `ignore_changes` | Ignore drift on listed attributes (e.g., changed by autoscaling) |
| `replace_triggered_by` | Force replacement when another resource/attribute changes |
| `precondition` / `postcondition` | Custom validation checks before/after apply |

Other meta-arguments: `depends_on`, `count`, `for_each`, `provider`.

---

## Key Exam/Interview Points

- IaC = infrastructure defined in **version-controlled code**; Terraform is **declarative** and **idempotent**
- Workflow: **`init` → `plan` → `apply`** (and `destroy`); save plans with `-out` in pipelines
- Terraform is **multi-cloud**; CloudFormation is AWS-only; Ansible is primarily **configuration management**
- **OpenTofu** is the open-source fork created after Terraform moved to the **BSL** license (2023)
- `-/+` in a plan means **replace** (destroy and recreate) — watch for it on stateful resources
- **Data sources** read existing infrastructure; **resources** manage it
- **Locals** are internal; **variables** are inputs; **outputs** expose values
- Command-line `-var` has the **highest precedence**; variable `default` the lowest
- Prefer **`for_each` over `count`** for collections to avoid index-shift recreation
- `prevent_destroy` protects critical resources; `ignore_changes` tolerates external modification
- `sensitive = true` hides values in CLI output but they are **still stored in state**

---

*Last updated: December 2026*
