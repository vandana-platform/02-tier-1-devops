# main.tf
# Defines one EC2 instance in the default VPC and the security group it uses

data "aws_vpc" "default" {
  default = true
}

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.18-x86_64"]
  }
}

resource "aws_security_group" "ec2_security_group" {
  name        = "${var.project_name}-sg"
  description = "No inbound rule. All outbound traffic is allowed"
  vpc_id      = data.aws_vpc.default.id

  # Written as an empty list, so that a rule added by hand shows up in the next plan.
  ingress = []

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.project_name}-sg"
  }
}

resource "aws_instance" "ec2_instance" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.ec2_security_group.id]

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  # Runs once, at the first boot. It writes one labelled line to the console: the
  # operating system, the status code of one HTTPS request to the EC2 endpoint of
  # the Region, and the status code of a metadata request without a token.
  # The line holds no address and no secret.
  user_data = <<-EOT
    #!/bin/bash
    os_id="$(. /etc/os-release && echo "$ID-$VERSION_ID")"
    https_status=000
    attempt=0
    while [ "$attempt" -lt 30 ]; do
      attempt=$((attempt + 1))
      https_status="$(curl -s -o /dev/null -w '%%{http_code}' --max-time 5 https://ec2.${var.aws_region}.amazonaws.com/)"
      if [ "$https_status" != "000" ]; then
        break
      fi
      sleep 10
    done
    metadata_v1="$(curl -s -o /dev/null -w '%%{http_code}' --max-time 5 http://169.254.169.254/latest/meta-data/)"
    echo "EC2-STARTUP-CHECK os=$os_id https_status=$https_status metadata_v1_status=$metadata_v1 attempts=$attempt" > /dev/console
  EOT

  tags = {
    Name = var.project_name
  }
}
