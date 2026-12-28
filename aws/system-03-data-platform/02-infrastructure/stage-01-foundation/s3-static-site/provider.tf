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
