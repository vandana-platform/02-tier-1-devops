# Test fixture. It is not part of what this project provides.
#
# It exists only to prove behavior: one instance in each private subnet and one
# in the first public subnet each ask a public service which address they are
# seen from, and write the answer as one labelled line to their console.
#
# Nothing here is created unless enable_test_fixture is true. The default is
# false, and then the image lookup below does not run either.
# No key pair, no IAM role and no inbound rule: the instances cannot be reached.

locals {
  fixture_user_data = <<-EOT
    #!/bin/bash
    # Asks a public service which address this instance is seen from and
    # writes one labelled line to the console. No secret is on this instance.
    seen=""
    attempt=0
    while [ "$attempt" -lt 30 ]; do
      attempt=$((attempt + 1))
      seen="$(curl -s --max-time 5 https://checkip.amazonaws.com | tr -d '[:space:]')"
      if echo "$seen" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; then
        break
      fi
      seen=""
      sleep 10
    done
    if [ -z "$seen" ]; then
      seen="NONE"
    fi
    line="PLAT-FIXTURE-CHECK seen_from=$seen attempts=$attempt"
    echo "$line" > /dev/console
    echo "$line"
  EOT
}

data "aws_ami" "fixture" {
  count       = var.enable_test_fixture ? 1 : 0
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "state"
    values = ["available"]
  }
}

resource "aws_security_group" "fixture" {
  count       = var.enable_test_fixture ? 1 : 0
  name        = "${var.project_name}-fixture"
  description = "Test fixture. No inbound rule. Outbound HTTPS only."
  vpc_id      = aws_vpc.main.id

  egress {
    description = "HTTPS, to reach the address check service"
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

resource "aws_instance" "fixture_private" {
  count                       = var.enable_test_fixture ? length(aws_subnet.private) : 0
  ami                         = data.aws_ami.fixture[0].id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.private[count.index].id
  vpc_security_group_ids      = [aws_security_group.fixture[0].id]
  associate_public_ip_address = false
  user_data                   = local.fixture_user_data

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name = "${var.project_name}-fixture-private-${count.index + 1}"
    Role = "test-fixture"
  }

  depends_on = [
    aws_nat_gateway.main,
    aws_route_table_association.private,
    aws_route_table_association.public,
  ]
}

resource "aws_instance" "fixture_public" {
  count                       = var.enable_test_fixture ? 1 : 0
  ami                         = data.aws_ami.fixture[0].id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public[0].id
  vpc_security_group_ids      = [aws_security_group.fixture[0].id]
  associate_public_ip_address = true
  user_data                   = local.fixture_user_data

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name = "${var.project_name}-fixture-public-1"
    Role = "test-fixture"
  }

  depends_on = [
    aws_internet_gateway.main,
    aws_route_table_association.public,
  ]
}
