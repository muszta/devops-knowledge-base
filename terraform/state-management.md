# Terraform State Management

**State** is how Terraform remembers what it has built. The **state file** (`terraform.tfstate`) maps resources in your code to **real-world objects** (e.g., `aws_instance.web` → `i-0abc123`), stores their attributes, and tracks dependencies. Managing state correctly — **remote storage, locking, and security** — is one of the most important skills for using Terraform in a team.

---

## What State Does

| Purpose | Description |
|---|---|
| **Mapping** | Links each resource address to a real object ID |
| **Metadata** | Tracks dependencies so resources are destroyed in the right order |
| **Performance** | Caches attribute values (refresh can be skipped with `-refresh=false`) |
| **Diffing** | `plan` compares code ↔ state ↔ real infrastructure |

- State is a **JSON** file — never edit it by hand; use `terraform state` commands
- Without state, Terraform would not know which resources it owns

> ⚠️ State contains **all resource attributes in plaintext** — including database passwords, private keys, and tokens, even if marked `sensitive`. Treat it like a secret.

---

## Local vs Remote State

| | Local State | Remote State |
|---|---|---|
| **Location** | `terraform.tfstate` in the working directory | S3, HCP Terraform, Azure Blob, GCS, etc. |
| **Team use** | ❌ Not shareable | ✅ Shared single source of truth |
| **Locking** | Only on the local machine | ✅ Prevents concurrent applies |
| **Security** | Sits on a laptop, easily committed to Git by accident | Encryption at rest, IAM access control |
| **Durability** | Lost if the laptop dies | Versioned, backed up |

> 💡 Local state is fine for learning. Anything shared or long-lived should use a **remote backend**.

---

## S3 Backend (AWS)

The most common backend for AWS teams.

```hcl
terraform {
  backend "s3" {
    bucket       = "mycompany-terraform-state"
    key          = "prod/network/terraform.tfstate"
    region       = "eu-central-1"
    encrypt      = true
    use_lockfile = true     # native S3 locking (Terraform >= 1.10)
  }
}
```

### Native S3 Locking (`use_lockfile`)
- Introduced in **Terraform 1.10**, GA in **1.11** (OpenTofu 1.10 supports it too)
- Uses **S3 conditional writes** to create a `<key>.tflock` file next to the state
- **No DynamoDB table required** — this is now the recommended approach

### Legacy DynamoDB Locking

```hcl
terraform {
  backend "s3" {
    bucket         = "mycompany-terraform-state"
    key            = "prod/network/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "terraform-locks"   # deprecated
  }
}
```

- Needs a DynamoDB table with partition key **`LockID`** (String)
- **Deprecated** — still works but will be removed in a future version
- Migration: enable both `use_lockfile = true` and `dynamodb_table` temporarily, then remove `dynamodb_table`

### State Bucket Best Practices
- ✅ Enable **versioning** (recover from corrupt/bad state)
- ✅ Enable **encryption** (SSE-S3 or SSE-KMS)
- ✅ **Block all public access**
- ✅ Restrict access with **IAM policies** (CI role read/write; developers read-only in prod)
- ✅ Separate state per environment/component (`key` path or separate buckets/accounts)
- ✅ Create the state bucket itself in a small "bootstrap" config

> ⚠️ Backend blocks **cannot use variables**. Use partial configuration instead: `terraform init -backend-config=prod.s3.tfbackend`.

### Changing Backends

```bash
terraform init -migrate-state      # copy state to the new backend
terraform init -reconfigure        # use new backend config, ignore existing
```

### Other Backends

| Backend | Locking |
|---|---|
| **HCP Terraform** (`cloud` block) | Built-in; also remote runs, policies, UI |
| `azurerm` | Blob lease |
| `gcs` | Built-in |
| `kubernetes` | Lease object |
| `local` | Local file lock |

---

## Locking

- Prevents **two people/pipelines** from running `apply` on the same state at once (which could corrupt it)
- Acquired automatically for any state-writing operation
- If a run crashes, the lock may remain:

```bash
terraform force-unlock <LOCK_ID>
```

> ⚠️ Only `force-unlock` when you're **sure** nobody else is running Terraform.

---

## State Commands

| Command | Purpose |
|---|---|
| `terraform state list` | List all resources in state |
| `terraform state show aws_instance.web` | Show attributes of a resource |
| `terraform state mv <src> <dst>` | Rename/move a resource address (prefer `moved` blocks) |
| `terraform state rm <addr>` | Stop managing a resource (does **not** delete it; prefer `removed` blocks) |
| `terraform state pull` / `push` | Download / upload raw state (use with care) |
| `terraform show` | Human-readable view of state or a saved plan |
| `terraform output` | Read outputs from state |

```bash
terraform state list
terraform state show 'aws_s3_bucket.this["logs"]'
terraform state rm aws_instance.legacy
```

---

## Import Blocks

Bring **existing resources** (created manually or by another tool) under Terraform management. Since **Terraform 1.5**, imports are declarative and run through `plan`/`apply`.

```hcl
import {
  to = aws_s3_bucket.legacy
  id = "my-existing-bucket"
}

resource "aws_s3_bucket" "legacy" {
  bucket = "my-existing-bucket"
}
```

```bash
# Let Terraform write the resource config for you
terraform plan -generate-config-out=generated.tf
```

- `import` blocks support `for_each` (1.7+) for bulk imports
- Old CLI style still works: `terraform import aws_s3_bucket.legacy my-existing-bucket`

> 💡 Import blocks are reviewable in a PR and visible in the plan — much safer than the imperative CLI command.

---

## Moved & Removed Blocks

### `moved` — Refactor Without Destroying

```hcl
moved {
  from = aws_instance.server
  to   = aws_instance.web
}

moved {
  from = aws_vpc.main
  to   = module.network.aws_vpc.this
}
```

- Renaming a resource or moving it into a module would otherwise mean **destroy + recreate**
- `moved` tells Terraform it's the same object — plan shows a move, not replacement
- Keep `moved` blocks for a while (especially in shared modules) so all callers can upgrade

### `removed` — Stop Managing Without Destroying (1.7+)

```hcl
removed {
  from = aws_instance.legacy
  lifecycle {
    destroy = false
  }
}
```

---

## Drift

**Drift** = real infrastructure differs from state/code (e.g., someone changed a security group in the console).

| Action | Command |
|---|---|
| Detect drift (no changes proposed to code) | `terraform plan -refresh-only` |
| Accept real-world values into state | `terraform apply -refresh-only` |
| Revert infrastructure to match code | `terraform apply` |
| Detect drift with exit codes (CI) | `terraform plan -detailed-exitcode` → `0` no changes, `1` error, `2` changes |

> 💡 Run scheduled `plan -detailed-exitcode` jobs in CI to alert on drift. HCP Terraform offers built-in drift detection.

`terraform refresh` is **deprecated** — use `-refresh-only` instead.

---

## Workspaces

CLI **workspaces** let one configuration have **multiple independent state files**.

```bash
terraform workspace new staging
terraform workspace list
terraform workspace select prod
terraform workspace show
```

```hcl
resource "aws_instance" "web" {
  instance_type = terraform.workspace == "prod" ? "m7i.large" : "t3.micro"
}
```

- With S3, non-default workspace state is stored under `env:/<workspace>/<key>`
- Good for **short-lived/identical** environments (feature branches, ephemeral test envs)
- ⚠️ Not ideal for dev/staging/prod isolation — same backend, same credentials, easy to apply to the wrong workspace

| Approach | Pros | Cons |
|---|---|---|
| **Workspaces** | Little duplication | Shared backend/creds, hidden state, error-prone |
| **Directory per env** (`envs/dev`, `envs/prod`) calling shared modules | Explicit, separate backends & credentials | Some duplication |
| **Terragrunt / HCP Terraform workspaces / Stacks** | DRY, orchestration | Extra tooling |

> 💡 HCP Terraform "workspaces" are a different concept — each is a separate state + variables + run environment.

---

## Sensitive Data in State

- `sensitive = true` **only hides values in CLI output** — they are still in state in plaintext
- Protect state: encrypted backend, strict IAM, versioning, never commit `*.tfstate` to Git
- Prefer having AWS generate/manage secrets (e.g., RDS `manage_master_user_password = true` → Secrets Manager)
- **Ephemeral resources & write-only arguments** (Terraform 1.10/1.11+) let values be used **without ever being stored** in state or plan (e.g., `password_wo`)
- **OpenTofu** supports native **client-side state encryption**

```gitignore
# .gitignore
.terraform/
*.tfstate
*.tfstate.*
*.tfvars        # if they contain secrets
crash.log
```

---

## Key Exam/Interview Points

- State maps code to real resources and stores attributes **in plaintext** — protect it
- Use a **remote backend** with **locking** for team work
- S3 backend: **`use_lockfile = true`** gives native S3 locking (1.10+); **DynamoDB locking is deprecated**
- Enable **versioning + encryption + Block Public Access** on the state bucket
- Backend blocks **can't use variables** — use `-backend-config` partial configuration
- `terraform state rm` removes from state only — it does **not** destroy the resource
- **`import` blocks** (1.5+) and `-generate-config-out` replace imperative `terraform import`
- **`moved` blocks** refactor addresses without destroy/recreate
- `plan -refresh-only` detects drift; `-detailed-exitcode` returns **2** when changes exist
- CLI workspaces = multiple states for one config; prefer **separate directories/backends** for prod isolation
- `sensitive = true` hides output only; use **ephemeral/write-only** values to keep secrets out of state

---

*Last updated: December 2026*
