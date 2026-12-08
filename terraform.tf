terraform {
  required_version = ">= 1.11.0" # write-only arguments (database password)

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.70, < 7.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.7, < 4.0"
    }
  }

  # Partial configuration: bucket, key and region come from config/<env>.backend.
  backend "s3" {}
}

provider "aws" {
  region = var.aws_region

  # The Environment tag is also what the dev deploy role's permissions check.
  default_tags {
    tags = merge(
      {
        Project     = var.project_name
        Environment = var.environment
        ManagedBy   = "Terraform"
        Repository  = "wp-app"
      },
      var.tags
    )
  }
}
