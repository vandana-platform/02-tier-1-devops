# outputs.tf
# Defines the outputs that Terraform displays after the resources are created.
# None of them holds the password.

output "vpc_id" {
  description = "ID of the VPC"
  value       = aws_vpc.main.id
}

output "db_instance_id" {
  description = "Resource ID of the database instance"
  value       = aws_db_instance.main.id
}

output "db_endpoint" {
  description = "Endpoint of the database, name and port. The name holds a text that stands for the account and the Region"
  value       = aws_db_instance.main.endpoint
}

output "db_port" {
  description = "Port of the database"
  value       = aws_db_instance.main.port
}

output "db_subnet_group_name" {
  description = "Name of the DB subnet group"
  value       = aws_db_subnet_group.main.name
}

output "db_master_secret_arn" {
  description = "ARN of the secret in which RDS keeps the master password. It holds the AWS account number and not the password"
  value       = aws_db_instance.main.master_user_secret[0].secret_arn
}
