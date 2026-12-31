# versions.tf
# Specifies Terraform and provider version requirements
# Terraform 1.11 is the first version with write-only arguments.

terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.89"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}
