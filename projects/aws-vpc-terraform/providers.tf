provider "aws" {
  region = var.aws_region

  # Tags applied automatically to every taggable resource created by this provider.
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      Owner       = var.owner
      ManagedBy   = "Terraform"
      Repository  = "devops-knowledge-base/projects/aws-vpc-terraform"
    }
  }
}
