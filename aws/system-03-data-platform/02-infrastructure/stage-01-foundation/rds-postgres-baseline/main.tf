# main.tf
# A private PostgreSQL database on Amazon RDS, with a network of its own.

# The VPC has no internet gateway. DNS support and host names are on, because the name of the
# database, and the private name of the endpoint in fixture.tf, are resolved inside it.
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.project_name}-vpc"
  }
}

# Two private subnets in two zones: a DB subnet group needs at least two. Both use the main route
# table of the VPC, which holds the local route only.
resource "aws_subnet" "private_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "${var.aws_region}a"

  tags = {
    Name = "${var.project_name}-private-a"
  }
}

resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "${var.aws_region}b"

  tags = {
    Name = "${var.project_name}-private-b"
  }
}

resource "aws_db_subnet_group" "main" {
  name        = "${var.project_name}-subnet-group"
  description = "The two private subnets of ${var.project_name}"
  subnet_ids  = [aws_subnet.private_a.id, aws_subnet.private_b.id]

  tags = {
    Name = "${var.project_name}-subnet-group"
  }
}

# What may talk to the database carries this group. It is the way in for an application, and it
# opens nothing by itself.
resource "aws_security_group" "client" {
  name        = "${var.project_name}-client-sg"
  description = "Clients of the database. No inbound rule. PostgreSQL out, inside the VPC only"
  vpc_id      = aws_vpc.main.id

  # Written as an empty list, so that a rule added by hand shows up in the next plan.
  ingress = []

  egress {
    description = "PostgreSQL, inside the VPC"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [aws_vpc.main.cidr_block]
  }

  tags = {
    Name = "${var.project_name}-client-sg"
  }
}

# The database answers members of the client group and no address range. It opens no connection of
# its own, so it has no outbound rule.
resource "aws_security_group" "rds" {
  name        = "${var.project_name}-rds-sg"
  description = "The database. PostgreSQL in from the client group only. No outbound rule"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "PostgreSQL from the client group"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.client.id]
  }

  egress = []

  tags = {
    Name = "${var.project_name}-rds-sg"
  }
}

# One parameter: only SCRAM passwords are accepted. rds.force_ssl is not set here, because it is 1
# by default in this family, so the server refuses a connection without encryption anyway.
resource "aws_db_parameter_group" "main" {
  name        = "${var.project_name}-pg"
  family      = "postgres16"
  description = "PostgreSQL 16 of ${var.project_name}, SCRAM passwords only"

  parameter {
    name  = "rds.accepted_password_auth_method"
    value = "scram"
  }

  tags = {
    Name = "${var.project_name}-pg"
  }
}

resource "aws_db_instance" "main" {
  identifier     = "${var.project_name}-db"
  engine         = "postgres"
  engine_version = "16" # the newest minor version, while automatic minor upgrades are on
  instance_class = "db.t3.micro"

  allocated_storage = 20
  storage_type      = "gp3"
  storage_encrypted = true # with the AWS managed key aws/rds, because no key is named

  db_name  = "appdb"
  username = var.db_username

  # RDS makes the password and keeps it in AWS Secrets Manager. It is in no file of this project,
  # in no plan and not in the state.
  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.rds.id]
  parameter_group_name   = aws_db_parameter_group.main.name
  publicly_accessible    = false
  multi_az               = false

  auto_minor_version_upgrade = true
  backup_retention_period    = 1
  delete_automated_backups   = true

  # For a lab that is destroyed in the same session. A production database has both the other way.
  skip_final_snapshot = true
  deletion_protection = false

  tags = {
    Name = "${var.project_name}-db"
  }
}
