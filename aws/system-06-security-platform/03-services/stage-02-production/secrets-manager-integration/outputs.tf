# outputs.tf
# Defines the outputs that Terraform displays after the resources are created
# None of them holds the value of the secret.

output "secret_arn" {
  description = "ARN of the secret. It holds the AWS account number"
  value       = aws_secretsmanager_secret.db_credentials.arn
}

output "secret_name" {
  description = "Name of the secret"
  value       = aws_secretsmanager_secret.db_credentials.name
}

output "consumer_role_arn" {
  description = "ARN of the role that can read the secret. It holds the AWS account number"
  value       = aws_iam_role.secret_consumer.arn
}

output "consumer_role_name" {
  description = "Name of the role that can read the secret"
  value       = aws_iam_role.secret_consumer.name
}
