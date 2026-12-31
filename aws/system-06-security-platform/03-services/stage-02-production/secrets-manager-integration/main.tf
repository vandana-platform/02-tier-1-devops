# main.tf
# Defines one secret in AWS Secrets Manager, a role for Amazon EC2 with its instance profile,
# and the policy that lets this role read this one secret.
# The password exists only while Terraform runs. It is in neither the state nor a saved plan.

# A new password is generated in every plan and every apply. Which one reaches the secret is
# decided by secret_string_wo_version below, not here.
ephemeral "random_password" "db_password" {
  length           = 20
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "aws_secretsmanager_secret" "db_credentials" {
  name                    = "${var.project_name}-db-credentials"
  description             = "Database credentials managed by Terraform for ${var.project_name}"
  recovery_window_in_days = var.secret_recovery_window_days

  tags = {
    Name = "${var.project_name}-db-credentials"
  }
}

# The value is a JSON text with the user name and the password. The argument is write-only:
# Terraform hands the value to AWS and stores nothing of it. A new value is written only when
# secret_string_wo_version is raised.
resource "aws_secretsmanager_secret_version" "db_credentials" {
  secret_id = aws_secretsmanager_secret.db_credentials.id

  secret_string_wo = jsonencode({
    username = var.db_username
    password = ephemeral.random_password.db_password.result
  })
  secret_string_wo_version = 1
}

resource "aws_iam_role" "secret_consumer" {
  name = "${var.project_name}-consumer-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Principal = {
        Service = "ec2.amazonaws.com"
      }
      Action = "sts:AssumeRole"
    }]
  })

  tags = {
    Name = "${var.project_name}-consumer-role"
  }
}

# One action on one secret. No wildcard.
resource "aws_iam_policy" "secret_read" {
  name        = "${var.project_name}-secret-read"
  description = "Allow reading the value of the db credentials secret"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = aws_secretsmanager_secret.db_credentials.arn
    }]
  })

  tags = {
    Name = "${var.project_name}-secret-read"
  }
}

resource "aws_iam_role_policy_attachment" "secret_read" {
  role       = aws_iam_role.secret_consumer.name
  policy_arn = aws_iam_policy.secret_read.arn
}

# An instance takes a role only through an instance profile.
resource "aws_iam_instance_profile" "secret_consumer" {
  name = "${var.project_name}-consumer-profile"
  role = aws_iam_role.secret_consumer.name

  tags = {
    Name = "${var.project_name}-consumer-profile"
  }
}
