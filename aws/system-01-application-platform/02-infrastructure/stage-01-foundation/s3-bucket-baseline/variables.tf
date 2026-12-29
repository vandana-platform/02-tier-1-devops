# variables.tf
# Defines the input variables of the S3 bucket baseline

variable "aws_region" {
  description = "AWS region where resources will be deployed"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags"
  type        = string
  default     = "tier2-s3-bucket-baseline"
}

variable "bucket_name" {
  description = "Name of the S3 bucket. It must not be in use by any AWS account"
  type        = string
  default     = "plat-tier2-s3-bucket-baseline-01"
}
