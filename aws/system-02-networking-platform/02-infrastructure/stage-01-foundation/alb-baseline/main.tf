# main.tf
# Defines an internet-facing Application Load Balancer in the default VPC, the security
# group it uses, a target group and a listener for HTTP on port 80.
# The target group is empty unless the test fixture of fixture.tf is switched on.

data "aws_vpc" "default" {
  default = true
}

# Standard Availability Zones only. A Local Zone needs an opt-in, so this filter leaves it out.
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  # The first two zones of the Region, by name. Two is the least an Application Load Balancer accepts.
  zones = slice(sort(data.aws_availability_zones.available.names), 0, 2)
}

data "aws_subnet" "default" {
  for_each          = toset(local.zones)
  vpc_id            = data.aws_vpc.default.id
  availability_zone = each.key
  default_for_az    = true
}

resource "aws_security_group" "alb_sg" {
  name        = "${var.project_name}-alb-sg"
  description = "HTTP from the internet to the load balancer, HTTP from it to the VPC"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "HTTP from anywhere, the port of the listener"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP to targets in the VPC, for requests and health checks"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.default.cidr_block]
  }

  tags = {
    Name = "${var.project_name}-alb-sg"
  }
}

resource "aws_lb" "main" {
  name                       = "${var.project_name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb_sg.id]
  subnets                    = [for zone in local.zones : data.aws_subnet.default[zone].id]
  drop_invalid_header_fields = true

  # Off, so that terraform destroy can remove the load balancer.
  enable_deletion_protection = false

  tags = {
    Name = "${var.project_name}-alb"
  }
}

resource "aws_lb_target_group" "main" {
  name     = "${var.project_name}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    enabled             = true
    path                = "/"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
  }

  tags = {
    Name = "${var.project_name}-tg"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main.arn
  }

  tags = {
    Name = "${var.project_name}-http"
  }
}
