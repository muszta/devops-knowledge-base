# Terraform Providers

**Providers** are plugins that let Terraform talk to an API — AWS, Azure, GCP, Kubernetes, GitHub, Cloudflare, Datadog, and thousands more. Each provider supplies **resource types** and **data sources** (e.g., `aws_instance`, `aws_vpc`). Terraform core handles the graph, state, and plan logic; providers handle the actual API calls.

---

## How Providers Work

```
Terraform Core  ──(gRPC plugin protocol)──►  Provider plugin  ──(HTTPS)──►  Cloud API
```

- Providers are downloaded by `terraform init` from the **Terraform Registry** (`registry.terraform.io`) — OpenTofu uses `registry.opentofu.org`
- Stored locally in `.terraform/providers/`
- Each provider is **versioned independently** of Terraform itself

| Tier | Maintained by | Example |
|---|---|---|
| **Official** | HashiCorp | `hashicorp/aws`, `hashicorp/azurerm`, `hashicorp/google` |
| **Partner** | Technology vendor (verified) | `cloudflare/cloudflare`, `DataDog/datadog` |
| **Community** | Individuals/community | Various |

---

## The `terraform` Block & `required_providers`

Always declare which providers (and versions) your configuration needs.

```hcl
terraform {
  required_version = ">= 1.10, < 2.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
```

- `source` = `[hostname/]namespace/type` — hostname defaults to `registry.terraform.io`
- `required_version` constrains the **Terraform CLI** version
- `version` constrains the **provider** version

> ⚠️ Without `required_providers`, Terraform assumes `hashicorp/<name>` and picks the latest version — a future major release could break your code.

---

## Version Constraints

| Operator | Meaning | Example | Allows |
|---|---|---|---|
| `=` (or none) | Exact version | `= 6.2.0` | Only 6.2.0 |
| `!=` | Exclude a version | `!= 6.1.0` | Anything but 6.1.0 |
| `>`, `>=`, `<`, `<=` | Comparison | `>= 5.0` | 5.0 and newer |
| `~>` | **Pessimistic** — only rightmost component may increase | `~> 6.0` | `>= 6.0, < 7.0` |
| `~>` | | `~> 6.2.1` | `>= 6.2.1, < 6.3.0` |

> 💡 **Best practice**: root modules use `~> X.Y` for providers (allow minor/patch upgrades, block breaking majors). Reusable modules should use a **minimum** version (`>= 5.0`) so they don't over-constrain callers.

---

## The Dependency Lock File

`terraform init` creates **`.terraform.lock.hcl`**, recording the **exact provider versions** and their **checksums**.

```hcl
provider "registry.terraform.io/hashicorp/aws" {
  version     = "6.2.0"
  constraints = "~> 6.0"
  hashes = [
    "h1:abc123...",
    "zh:def456...",
  ]
}
```

| Action | Command |
|---|---|
| Install versions from the lock file | `terraform init` |
| Upgrade within constraints | `terraform init -upgrade` |
| Add hashes for other platforms (e.g., CI on Linux, devs on Windows/macOS) | `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=windows_amd64` |
| List providers used | `terraform providers` |

- ✅ **Commit** `.terraform.lock.hcl` to Git — ensures everyone and CI use identical provider builds
- ❌ **Do not commit** the `.terraform/` directory (add it to `.gitignore`)
- The lock file tracks **providers only**, not modules

---

## Provider Configuration

```hcl
provider "aws" {
  region = "eu-central-1"
}
```

- Provider blocks configure settings like region, credentials, endpoints
- Belong in the **root module** only — child modules should inherit providers, not define their own configuration

### Aliases — Multiple Configurations

Use `alias` to have more than one configuration of the same provider (multi-region, multi-account).

```hcl
provider "aws" {
  region = "eu-central-1"          # default (no alias)
}

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

# ACM certificates for CloudFront must be in us-east-1
resource "aws_acm_certificate" "cdn" {
  provider          = aws.us_east_1
  domain_name       = "example.com"
  validation_method = "DNS"
}
```

### Passing Aliased Providers to Modules

```hcl
module "dr_vpc" {
  source = "./modules/vpc"
  providers = {
    aws = aws.us_east_1
  }
}
```

Inside the module, declare it can accept extra configurations:

```hcl
terraform {
  required_providers {
    aws = {
      source                = "hashicorp/aws"
      configuration_aliases = [aws.replica]
    }
  }
}
```

### Multi-Account via Assume Role

```hcl
provider "aws" {
  alias  = "prod"
  region = "eu-central-1"

  assume_role {
    role_arn     = "arn:aws:iam::111122223333:role/TerraformDeployRole"
    session_name = "terraform"
  }
}
```

> 💡 AWS provider v6 also supports a per-resource **`region` argument**, so many multi-region setups no longer need a separate aliased provider per region.

---

## AWS Provider Authentication

The AWS provider uses the standard **AWS SDK credential chain**, in this order:

| # | Source | Notes |
|---|---|---|
| 1 | Provider block arguments (`access_key`, `secret_key`) | ❌ Never hardcode credentials |
| 2 | Environment variables | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN`, `AWS_PROFILE`, `AWS_REGION` |
| 3 | Shared credentials/config files | `~/.aws/credentials`, `~/.aws/config` (`profile = "dev"`) |
| 4 | SSO / IAM Identity Center | `aws sso login --profile dev` |
| 5 | Web identity / OIDC | GitHub Actions, GitLab CI, EKS IRSA / Pod Identity |
| 6 | Container credentials | ECS task role |
| 7 | Instance metadata (IMDS) | EC2 instance profile |

```bash
# Local development with IAM Identity Center
aws sso login --profile dev
export AWS_PROFILE=dev
terraform plan
```

```hcl
# GitHub Actions: use OIDC (aws-actions/configure-aws-credentials) — no long-lived keys
provider "aws" {
  region = "eu-central-1"
}
```

> ⚠️ Never put access keys in `.tf` files or commit them. Prefer **short-lived credentials**: SSO locally, **OIDC** in CI/CD, IAM roles on AWS compute.

---

## `default_tags`

Apply tags to **every taggable resource** created by a provider.

```hcl
provider "aws" {
  region = "eu-central-1"

  default_tags {
    tags = {
      Environment = "prod"
      Project     = "webshop"
      ManagedBy   = "terraform"
    }
  }
}

resource "aws_s3_bucket" "logs" {
  bucket = "webshop-prod-logs"
  tags = {
    Name = "logs"            # merged with default_tags
  }
}
```

- Resource-level `tags` **override** default tags with the same key
- The merged result is visible in the `tags_all` attribute
- Great for cost allocation and ownership tracking

> 💡 Some resources (e.g., Auto Scaling Group instances via launch templates) need tags propagated explicitly — `default_tags` only applies to resources the provider creates directly.

---

## Other Useful Providers

| Provider | Use |
|---|---|
| `hashicorp/random` | Random strings, passwords, pet names, IDs |
| `hashicorp/tls` | Generate keys and certificates |
| `hashicorp/kubernetes` / `hashicorp/helm` | Manage K8s objects and Helm releases |
| `hashicorp/null` / `terraform_data` (built-in) | Triggers and glue logic |
| `hashicorp/local` | Read/write local files |
| `integrations/github` | Repos, teams, branch protections |

---

## Key Exam/Interview Points

- Providers are **plugins** downloaded by `terraform init`; they translate HCL into API calls
- Declare providers in **`required_providers`** with `source` and `version`
- `~> 6.0` means **>= 6.0 and < 7.0**; `~> 6.2.1` means **>= 6.2.1 and < 6.3.0**
- **Commit `.terraform.lock.hcl`**, never the `.terraform/` directory
- `terraform init -upgrade` updates providers within constraints and rewrites the lock file
- Use **`alias`** for multiple regions/accounts; reference with `provider = aws.alias_name`
- Pass providers to modules via the **`providers`** map; modules declare `configuration_aliases`
- Provider configuration belongs in the **root module**, not in reusable child modules
- AWS auth follows the **SDK credential chain** — prefer SSO, OIDC, and IAM roles over static keys
- **`default_tags`** applies tags to all resources; resource tags override matching keys (`tags_all` shows the merge)

---

*Last updated: December 2026*
