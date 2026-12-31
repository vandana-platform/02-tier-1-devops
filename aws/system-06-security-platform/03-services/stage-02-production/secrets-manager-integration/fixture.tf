# fixture.tf
# Test fixture. It is not part of what this project provides.
#
# It exists only to prove behavior: one small instance with the instance profile of main.tf
# asks for the secret and reports on its console whether it was allowed to read it.
#
# Nothing here is created unless enable_test_fixture is true. The default is false, and then
# the lookups below do not run either.
# No key pair and no inbound rule. The instance has a public address, because Secrets Manager is
# reached over the internet from the default VPC. Outbound traffic is HTTPS only.

locals {
  fixture_count = var.enable_test_fixture ? 1 : 0
}

data "aws_vpc" "default" {
  count   = local.fixture_count
  default = true
}

# Standard Availability Zones only. A Local Zone needs an opt-in, so this filter leaves it out.
data "aws_availability_zones" "available" {
  count = local.fixture_count
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

# The default subnet of the first zone of the Region, by name.
data "aws_subnet" "default" {
  count             = local.fixture_count
  vpc_id            = data.aws_vpc.default[0].id
  availability_zone = sort(data.aws_availability_zones.available[0].names)[0]
  default_for_az    = true
}

data "aws_ami" "fixture" {
  count       = local.fixture_count
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.18-x86_64"]
  }
}

resource "aws_security_group" "fixture" {
  count       = local.fixture_count
  name        = "${var.project_name}-fixture-sg"
  description = "Test fixture. No inbound rule. HTTPS out only"
  vpc_id      = data.aws_vpc.default[0].id

  # Written as an empty list, so that a rule added by hand shows up in the next plan.
  ingress = []

  egress {
    description = "HTTPS to the AWS endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-fixture-sg"
    Role = "test-fixture"
  }
}

resource "aws_instance" "fixture" {
  count                       = local.fixture_count
  ami                         = data.aws_ami.fixture[0].id
  instance_type               = "t3.micro"
  subnet_id                   = data.aws_subnet.default[0].id
  vpc_security_group_ids      = [aws_security_group.fixture[0].id]
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.secret_consumer.name

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  # Runs once, at the first boot, and writes one labelled line to the console.
  # The value of the secret is never printed and never written to a file: --query keeps the
  # version label only. Of an error only its code is kept, because the text names the role with
  # the account number. A new permission can take a moment to work, so the first request is
  # repeated for up to five minutes. The second request, for a secret this role has no
  # permission for, is made only after the first one succeeded.
  user_data = <<-EOT
    #!/bin/bash
    export AWS_DEFAULT_REGION=${var.aws_region} AWS_PAGER=
    ask() {
      answer="$(aws secretsmanager get-secret-value --secret-id "$1" --query 'VersionStages[0]' --output text --cli-connect-timeout 5 --cli-read-timeout 10 2>&1)"
      if [ "$?" -eq 0 ]; then
        if [ "$answer" = "AWSCURRENT" ]; then result=ok; else result=unexpected; fi
      else
        result="$(printf '%s' "$answer" | grep -o 'An error occurred ([A-Za-z]*)' | head -n 1 | tr -d '()' | awk '{print $NF}')"
        result="$${result:-no-error-code}"
      fi
      answer=
    }
    attempt=0
    first=not-asked
    while [ "$attempt" -lt 30 ]; do
      attempt=$((attempt + 1))
      ask '${aws_secretsmanager_secret.db_credentials.name}'
      first="$result"
      if [ "$first" = "ok" ]; then
        break
      fi
      sleep 10
    done
    second=not-asked
    if [ "$first" = "ok" ]; then
      ask '${var.project_name}-another-secret'
      second="$result"
    fi
    label=none
    if [ "$first" = "ok" ]; then
      label=AWSCURRENT
    fi
    echo "SECRET-FIXTURE read=$first label=$label another_secret=$second attempts=$attempt" > /dev/console
  EOT

  tags = {
    Name = "${var.project_name}-fixture"
    Role = "test-fixture"
  }

  # The permission and the value are there before the instance asks.
  depends_on = [
    aws_iam_role_policy_attachment.secret_read,
    aws_secretsmanager_secret_version.db_credentials,
  ]
}
