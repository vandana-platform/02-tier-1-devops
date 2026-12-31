# provider.tf
# Configures the AWS provider used by Terraform.
# default_tags puts the common tags on every resource that takes tags.

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      Tier      = "tier2"
      ManagedBy = "terraform"
    }
  }
}
