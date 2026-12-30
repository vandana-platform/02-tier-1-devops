# variables.tf
# Defines the input variables of the load balancer project

variable "aws_region" {
  description = "AWS region where the resources are deployed"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags, and the base of the resource names"
  type        = string
  default     = "tier2-alb-baseline"
}

variable "enable_test_fixture" {
  description = "Creates the test fixture of fixture.tf, two small instances behind the load balancer and their security group, used only to prove behavior. It is not part of what this project provides. Leave it false for normal use."
  type        = bool
  default     = false
}
