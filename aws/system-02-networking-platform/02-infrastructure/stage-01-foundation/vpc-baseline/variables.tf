variable "aws_region" {
  description = "AWS region the VPC is created in. The default zones below belong to this region."
  type        = string
  default     = "us-east-1"
}
variable "project_name" {
  description = "Prefix for the Name tag of every resource and the value of the Project tag."
  type        = string
  default     = "tier2-vpc-baseline"
}
variable "vpc_cidr" {
  description = "IPv4 range of the VPC."
  type        = string
  default     = "10.0.0.0/16"
}
variable "public_subnet_cidrs" {
  description = "IPv4 ranges of the public subnets, one subnet per entry. Entry N is placed in zone N of availability_zones."
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}
variable "private_subnet_cidrs" {
  description = "IPv4 ranges of the private subnets, one subnet per entry. Entry N is placed in zone N of availability_zones."
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24"]
}
variable "availability_zones" {
  description = "Availability zones for the subnets, matched to the subnet lists by position. They are fixed names for us-east-1: change them when aws_region changes."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}
variable "enable_test_fixture" {
  description = "Creates the test fixture of fixture.tf, three small instances and one security group, used only to prove behavior. It is not part of what this project provides. Leave it false for normal use."
  type        = bool
  default     = false
}
