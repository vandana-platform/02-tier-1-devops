variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags"
  type        = string
  default     = "tier2-s3-static-site"
}

variable "bucket_name" {
  description = "S3 bucket name for static website"
  type        = string
}
