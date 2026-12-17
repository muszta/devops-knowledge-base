terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # Works with the 5.x and 6.x provider lines (only stable resources/arguments are used).
      version = ">= 5.0, < 7.0"
    }
  }

  # Local state is fine for a learning project.
  # For real/team usage, switch to a remote backend, e.g.:
  #
  # backend "s3" {
  #   bucket       = "<STATE_BUCKET_NAME>"
  #   key          = "projects/aws-vpc-terraform/terraform.tfstate"
  #   region       = "eu-central-1"
  #   use_lockfile = true # S3 native locking (Terraform >= 1.10)
  #   encrypt      = true
  # }
}
