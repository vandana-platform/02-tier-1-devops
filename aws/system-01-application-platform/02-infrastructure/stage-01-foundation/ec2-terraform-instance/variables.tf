# variables.tf
# Defines the input variables of the EC2 instance project

variable "aws_region" {
  description = "AWS region where resources will be deployed"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags, and the base of the resource names"
  type        = string
  default     = "tier2-ec2-terraform-instance"
}

variable "instance_type" {
  description = "EC2 instance type to launch. It must be an x86_64 type, as the machine image is"
  type        = string
  default     = "t3.micro"
}
