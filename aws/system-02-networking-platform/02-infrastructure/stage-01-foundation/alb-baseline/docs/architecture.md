# Architecture: ALB Baseline

How the load balancer, its listener, its target group and its security group are declared in Terraform, what they read from the account, and how they relate.

---

## Overview

This project provisions one internet-facing Application Load Balancer with a security group, a target group and an HTTP listener, using Terraform. It goes into the default VPC of the Region, which the code reads and does not create. It serves as the **foundation-level traffic entry capability** for the Networking Platform (`system-02`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-02-networking-platform
    └── 02-infrastructure
        └── stage-01-foundation
            └── alb-baseline
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The values below are the defaults of `variables.tf` and the values written in `main.tf` and `fixture.tf`.

```
Default VPC of the Region, first two standard zones by name  (read, not created)
│
├── Security group  tier2-alb-baseline-alb-sg
│   ├── inbound   TCP 80 from 0.0.0.0/0
│   └── outbound  TCP 80 to the range of the VPC
│
├── Application Load Balancer  tier2-alb-baseline-alb
│   ├── scheme     internet-facing, one default subnet in each of the two zones
│   ├── settings   invalid header fields dropped, deletion protection off
│   └── Listener   HTTP, port 80, default action: forward
│                      │
│                      ▼
├── Target group  tier2-alb-baseline-tg
│   ├── targets       by instance ID, HTTP, port 80
│   └── health check  path /, every 30 s, time limit 5 s, 2 to be healthy, 3 to be unhealthy
│
└── Test fixture, only when enable_test_fixture is true
    ├── Security group  tier2-alb-baseline-fixture-sg
    │   ├── inbound   TCP 80 from the load balancer's group
    │   └── outbound  no rule
    └── Two instances  tier2-alb-baseline-fixture-1 and -2, one in each zone,
                       registered in the target group on port 80

Not declared: an HTTPS listener, a certificate, access logs, a DNS record,
a web application firewall, the routing algorithm, the idle timeout.
```

What is not declared is left to the default of the service, or is left out on purpose (`docs/design-decisions.md`, decisions 2, 5 and 7).

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | Three data sources, for the default VPC, the zones and the default subnets, and the four resource blocks: the security group, the load balancer, the target group and the listener |
| `fixture.tf` | The test fixture: an image lookup, one security group, two instances and two registrations. Created only when `enable_test_fixture` is true. Not part of what the project provides |
| `variables.tf` | Three typed input variables, each with a description and a default: the region, the project name and the switch of the test fixture |
| `outputs.tf` | Four outputs: two ARNs, the DNS name and the security group ID |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the AWS provider constraint |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

---

## Resource Architecture

```
data.aws_vpc.default          data.aws_availability_zones.available
   │        │                              │
   │        └───────────────┬──────────────┘
   │                        ▼
   │              data.aws_subnet.default  (one per zone)
   ├──────────────┐         │
   ▼              ▼         │
aws_lb_target_group.main    │
   │   aws_security_group.alb_sg
   │              │         │
   │              ▼         ▼
   │            aws_lb.main
   │                 │
   └───────┬─────────┘
           ▼
aws_lb_listener.http
```

`main.tf` takes the first two names of the sorted zone list as `local.zones` and reads the default subnet of each. The load balancer refers to those two subnets and to its security group; the listener refers to the ARN of the load balancer and to the ARN of the target group. So the load balancer and the target group exist before the listener that joins them.

### `aws_security_group`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-alb-sg` added, default `tier2-alb-baseline-alb-sg` |
| `vpc_id` | The `id` of `data.aws_vpc.default` |
| `ingress` | One rule: TCP, port 80, from `0.0.0.0/0` |
| `egress` | One rule: TCP, port 80, to the `cidr_block` of the default VPC |
| `Name` tag | The name of the group |

### `aws_lb`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-alb` added, default `tier2-alb-baseline-alb` |
| `load_balancer_type` | `application` |
| `internal` | `false`, so it is internet-facing |
| `security_groups` | The `id` of `aws_security_group.alb_sg` |
| `subnets` | The `id` of the default subnet of each zone in `local.zones` |
| `drop_invalid_header_fields` | `true` |
| `enable_deletion_protection` | `false` |
| `Name` tag | The name of the load balancer |

### `aws_lb_target_group`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-tg` added, default `tier2-alb-baseline-tg` |
| `port`, `protocol` | 80, `HTTP` |
| `vpc_id` | The `id` of `data.aws_vpc.default` |
| `health_check` | `path` is `/`, `interval` 30, `timeout` 5, `healthy_threshold` 2, `unhealthy_threshold` 3 |
| `Name` tag | The name of the target group |

### `aws_lb_listener`

| Attribute | Value |
|---|---|
| `load_balancer_arn` | The `arn` of `aws_lb.main` |
| `port`, `protocol` | 80, `HTTP` |
| `default_action` | `forward` to the `arn` of `aws_lb_target_group.main` |
| `Name` tag | `var.project_name` with `-http` added |

### Test fixture (`fixture.tf`)

Created only when `enable_test_fixture` is true. With the default, none of it exists and the image lookup does not run.

| Attribute | Value |
|---|---|
| `data.aws_ami.fixture` | The newest image owned by Amazon whose name matches `al2023-ami-2023.*-kernel-6.18-x86_64` |
| `aws_security_group.fixture` | In: TCP port 80 from the load balancer's security group. Out: `egress = []`, no rule |
| `aws_instance.fixture` | One `t3.micro` in each zone. No public address, no key pair, metadata token required, root volume gp3 and encrypted |
| `user_data` | A script that writes a page with the zone name and serves it on port 80 with Python, as the user `nobody` |
| `aws_lb_target_group_attachment.fixture` | One registration for each instance, on port 80 |
| `Role` tag | `test-fixture`, on the security group and both instances |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider (hashicorp/aws, region from var.aws_region, default tags)
     │  reads the default VPC, the zones and the two default subnets
     │  then calls the Amazon EC2 and Elastic Load Balancing APIs
     ▼
security group ──► load balancer ──► listener ◄── target group
     │
     ▼
terraform.tfstate (local)  ──►  outputs: alb_arn, alb_dns_name, target_group_arn, alb_security_group_id
```

The way of one request, with the test fixture on:

```
client on the internet
   │  HTTP to the DNS name, port 80
   ▼
load balancer node in one of the two zones
   │  the listener's default action: forward to the target group
   ▼
a healthy target, over its private address, port 80
   │  one line: ALB-FIXTURE zone=<zone>
   ▼
back through the load balancer to the client
```

The load balancer sends requests to targets over private addresses, so a target needs no public one ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)).

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-alb-baseline` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The project name with `-alb-sg`, `-alb`, `-tg`, `-http`, `-fixture-sg`, `-fixture-1` or `-fixture-2` | Each resource in `main.tf` and `fixture.tf` |
| `Role` | `test-fixture` | The security group and the instances in `fixture.tf` |

The root volumes of the two instances get the default tags and no `Name`: the tags written on an instance apply to the instance and not to its disks ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). A registration in the target group carries no tag.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

Local state is enough for a single person working on a lab. It has no shared copy: two people cannot work on it safely, and a lost file means that every resource must be imported or removed by hand. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 10).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. It configures the provider, so the default VPC, the zones, the subnets and the image are looked up in it. No ID is written in the code, so nothing else has to change. The Region you name needs a default VPC with a default subnet in its first two standard zones.

```bash
terraform plan -var="aws_region=us-west-2"
```
