variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags"
  type        = string
  default     = "tier2-cloudwatch-baseline"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

variable "log_group_name" {
  description = "CloudWatch log group name"
  type        = string
  default     = "/platform/application"
}

variable "retention_days" {
  description = "Log retention in days"
  type        = number
  default     = 7
}
