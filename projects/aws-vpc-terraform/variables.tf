variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "eu-central-1"
}

variable "project_name" {
  description = "Short project name, used as a prefix for resource names."
  type        = string
  default     = "devops-demo"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,24}$", var.project_name))
    error_message = "project_name must be 3-24 characters: lowercase letters, digits and hyphens."
  }
}

variable "environment" {
  description = "Environment name (e.g. dev, staging, prod)."
  type        = string
  default     = "dev"
}

variable "owner" {
  description = "Owner tag value (a name or team, not an email)."
  type        = string
  default     = "devops-learner"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block, e.g. 10.0.0.0/16."
  }
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for the public subnets (one per AZ, exactly 2)."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) == 2
    error_message = "Provide exactly 2 public subnet CIDRs (one per AZ)."
  }
}

variable "private_subnet_cidrs" {
  description = "CIDR blocks for the private subnets (one per AZ, exactly 2)."
  type        = list(string)
  default     = ["10.0.11.0/24", "10.0.12.0/24"]

  validation {
    condition     = length(var.private_subnet_cidrs) == 2
    error_message = "Provide exactly 2 private subnet CIDRs (one per AZ)."
  }
}

variable "enable_nat_gateway" {
  description = "Create a single NAT Gateway so private subnets get outbound internet. Costs money per hour + per GB."
  type        = bool
  default     = true
}

variable "app_port" {
  description = "Port the application listens on (matches the dockerized-app project)."
  type        = number
  default     = 8000
}

variable "allowed_http_cidrs" {
  description = "CIDR blocks allowed to reach the web tier on HTTP/HTTPS."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
