# fixture.tf
# Test fixture. It is not part of what this project provides.
#
# It exists only to prove behavior: one small instance in each zone of the load balancer
# answers on port 80 with the name of the zone it runs in.
#
# Nothing here is created unless enable_test_fixture is true. The default is false, and then
# the image lookup below does not run either.
# No key pair, no public address and no outbound rule. Port 80 is open to the load balancer only.

locals {
  fixture_count = var.enable_test_fixture ? length(local.zones) : 0

  # The zone comes from the instance's own metadata, read with a token. Nothing is downloaded:
  # the page is served by the Python that Amazon Linux 2023 brings with it.
  fixture_user_data = <<-EOT
    #!/bin/bash
    metadata=http://169.254.169.254/latest
    token="$(curl -s --max-time 5 --retry 5 -X PUT -H 'X-aws-ec2-metadata-token-ttl-seconds: 300' "$metadata/api/token")"
    zone="$(curl -s --max-time 5 --retry 5 -H "X-aws-ec2-metadata-token: $token" "$metadata/meta-data/placement/availability-zone")"
    mkdir -p /srv/alb-fixture
    echo "ALB-FIXTURE zone=$zone" > /srv/alb-fixture/index.html
    cat > /etc/systemd/system/alb-fixture.service <<'UNIT'
    [Unit]
    Description=Test page behind the load balancer
    After=network.target

    [Service]
    ExecStart=/usr/bin/python3 -m http.server 80 --directory /srv/alb-fixture
    User=nobody
    AmbientCapabilities=CAP_NET_BIND_SERVICE
    Restart=always
    RestartSec=5

    [Install]
    WantedBy=multi-user.target
    UNIT
    systemctl daemon-reload
    systemctl enable --now alb-fixture.service
  EOT
}

data "aws_ami" "fixture" {
  count       = var.enable_test_fixture ? 1 : 0
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-6.18-x86_64"]
  }
}

resource "aws_security_group" "fixture" {
  count       = var.enable_test_fixture ? 1 : 0
  name        = "${var.project_name}-fixture-sg"
  description = "Test fixture. HTTP from the load balancer only. No outbound rule"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description     = "HTTP from the load balancer"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  # Written as an empty list, so that a rule added by hand shows up in the next plan.
  egress = []

  tags = {
    Name = "${var.project_name}-fixture-sg"
    Role = "test-fixture"
  }
}

resource "aws_instance" "fixture" {
  count                       = local.fixture_count
  ami                         = data.aws_ami.fixture[0].id
  instance_type               = "t3.micro"
  subnet_id                   = data.aws_subnet.default[local.zones[count.index]].id
  vpc_security_group_ids      = [aws_security_group.fixture[0].id]
  associate_public_ip_address = false
  user_data                   = local.fixture_user_data

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }

  tags = {
    Name = "${var.project_name}-fixture-${count.index + 1}"
    Role = "test-fixture"
  }
}

resource "aws_lb_target_group_attachment" "fixture" {
  count            = local.fixture_count
  target_group_arn = aws_lb_target_group.main.arn
  target_id        = aws_instance.fixture[count.index].id
  port             = 80
}
