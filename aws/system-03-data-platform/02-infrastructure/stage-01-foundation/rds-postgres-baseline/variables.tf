# variables.tf
# Defines the input variables of the RDS PostgreSQL project.
# There is no variable for the password: RDS makes it and keeps it in AWS Secrets Manager.

variable "aws_region" {
  description = "AWS region where the network, the database and the test fixture are deployed. The zones a and b of it are used"
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Value of the Project tag, set on every taggable resource through default_tags, and the base of the resource names"
  type        = string
  default     = "tier2-rds-postgres-baseline"
}

variable "db_username" {
  description = "Name of the master user of the database. It is no secret itself"
  type        = string
  default     = "dbadmin"
}

variable "enable_test_fixture" {
  description = "Creates the test fixture of fixture.tf, one small instance that logs in to the database, with what it needs to read the password, used only to prove behavior. It is not part of what this project provides. Leave it false for normal use."
  type        = bool
  default     = false
}
