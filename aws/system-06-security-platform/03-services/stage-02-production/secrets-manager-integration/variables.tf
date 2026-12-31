# variables.tf
# Defines the input variables of the secrets manager project

variable "aws_region" {
  description = "AWS region where the secret and the test fixture are deployed"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags, and the base of the resource names"
  type        = string
  default     = "tier2-secrets-manager-integration"
}

variable "db_username" {
  description = "User name stored in the secret beside the password. It is no secret itself"
  type        = string
  default     = "dbadmin"
}

variable "secret_recovery_window_days" {
  description = "Days AWS keeps a deleted secret before it is gone for good. 0 deletes it at once and frees its name, which is for a lab only. Otherwise 7 to 30"
  type        = number
  default     = 0

  validation {
    condition     = var.secret_recovery_window_days == 0 || (var.secret_recovery_window_days >= 7 && var.secret_recovery_window_days <= 30)
    error_message = "The recovery window is 0, or a number of days from 7 to 30."
  }
}

variable "enable_test_fixture" {
  description = "Creates the test fixture of fixture.tf, one small instance that reads the secret, and its security group, used only to prove behavior. It is not part of what this project provides. Leave it false for normal use."
  type        = bool
  default     = false
}
