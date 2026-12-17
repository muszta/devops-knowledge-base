# Project: AWS VPC with Terraform

Build a production-style **AWS VPC** from scratch with Terraform: 2 public + 2 private subnets across 2 Availability Zones, an Internet Gateway, a NAT Gateway, route tables and security groups. This is the network foundation the other projects (the [dockerized app](../dockerized-app/) and its [Kubernetes setup](../kubernetes-microservices/)) could run on.

---

## Goal

- Turn the theory from `aws/vpc-basics.md` into real, reproducible infrastructure
- Practice Terraform fundamentals: providers, variables, `count`, `for_each`, outputs, validation
- Understand public vs private subnets and how routing actually makes them "public"
- Get a feel for **cost-aware design** (the NAT Gateway is the only thing here that costs real money)

---

## Architecture

```mermaid
flowchart TB
    internet((Internet)) <--> igw[Internet Gateway]

    subgraph vpc["VPC 10.0.0.0/16"]
        subgraph aza["AZ a"]
            pub1["Public subnet 10.0.1.0/24<br/>NAT Gateway + Elastic IP"]
            priv1["Private subnet 10.0.11.0/24<br/>app servers"]
        end
        subgraph azb["AZ b"]
            pub2["Public subnet 10.0.2.0/24<br/>ALB / bastion"]
            priv2["Private subnet 10.0.12.0/24<br/>app servers"]
        end
    end

    igw <-->|"public RT: 0.0.0.0/0 → IGW"| pub1
    igw <-->|"public RT: 0.0.0.0/0 → IGW"| pub2
    priv1 -->|"private RT: 0.0.0.0/0 → NAT"| pub1
    priv2 -->|"private RT: 0.0.0.0/0 → NAT"| pub1
```

```
Security groups:
  web-sg : 80/443 from allowed_http_cidrs  ──►  app-sg : 8000 from web-sg only
```

| Resource | Count | Notes |
|---|---|---|
| VPC | 1 | DNS support + hostnames enabled |
| Public subnets | 2 | One per AZ, auto-assign public IP |
| Private subnets | 2 | One per AZ, no public IPs |
| Internet Gateway | 1 | Attached to the VPC |
| NAT Gateway + EIP | 0 or 1 | Single NAT in AZ a (toggle with `enable_nat_gateway`) |
| Route tables | 2 | `public` → IGW, `private` → NAT |
| Security groups | 2 | `web` (HTTP/HTTPS) and `app` (port 8000 from `web`) |

> 💡 All resources are tagged automatically via the provider's `default_tags` (Project, Environment, Owner, ManagedBy).

---

## Prerequisites

- An AWS account with permissions to manage VPC/EC2 networking resources
- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.6
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) configured with credentials (preferably SSO / short-lived credentials, not long-lived access keys)

```bash
aws sts get-caller-identity   # confirms which account/role you are using
```

---

## How to Run

```bash
cd projects/aws-vpc-terraform

# 1. Create your variables file
cp terraform.tfvars.example terraform.tfvars
# edit region, names, CIDRs; set enable_nat_gateway = false to avoid NAT costs

# 2. Initialise (downloads the AWS provider, creates .terraform.lock.hcl)
terraform init

# 3. Format + validate
terraform fmt -check
terraform validate

# 4. Preview the changes
terraform plan -out=tfplan

# 5. Apply
terraform apply tfplan

# 6. Inspect the outputs
terraform output
```

### Verify in AWS

```bash
VPC_ID=$(terraform output -raw vpc_id)

aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" \
  --query "Subnets[].{Name:Tags[?Key=='Name']|[0].Value,AZ:AvailabilityZone,CIDR:CidrBlock}" \
  --output table

aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC_ID" \
  --query "RouteTables[].Routes[]" --output table
```

You should see the public route table pointing `0.0.0.0/0` to `igw-...` and the private one pointing to `nat-...`.

---

## How to Clean Up

```bash
terraform destroy
```

> ⚠️ Don't forget this step. The **NAT Gateway** is billed per hour (plus per GB), and an **Elastic IP** is billed too. Destroying the stack removes both. Double-check in the console (VPC → NAT gateways, EC2 → Elastic IPs) that nothing is left behind.

---

## What I Learned

- A subnet is only "public" because its route table sends `0.0.0.0/0` to an **Internet Gateway** — there is no "public" flag on the subnet itself
- The NAT Gateway must live in a **public** subnet, and private subnets route to it
- `count` + list variables make it easy to stamp out one subnet per AZ
- `default_tags` on the provider keeps tagging consistent without repeating tags on every resource
- Standalone `aws_vpc_security_group_ingress_rule` resources are cleaner than inline `ingress {}` blocks (one rule = one resource, easier diffs)
- Referencing a security group (`app` allows traffic from `web`) is better than hardcoding CIDRs
- Variable `validation` blocks catch mistakes before anything hits the AWS API

## Possible Improvements

- One NAT Gateway **per AZ** for real high availability (and per-AZ private route tables)
- Add **VPC Flow Logs** to CloudWatch Logs or S3
- Add a free **S3 Gateway Endpoint** so S3 traffic skips the NAT (saves data-processing cost)
- Move state to an **S3 remote backend** with locking
- Refactor into a reusable module (`modules/vpc`) and add `dev` / `prod` environments
- Add `tflint`, `checkov` or `trivy config` to CI to catch misconfigurations
- Deploy an ALB in the public subnets and the [dockerized app](../dockerized-app/) on ECS Fargate in the private subnets

---

*Last updated: December 2026*
