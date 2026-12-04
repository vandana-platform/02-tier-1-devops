# Architecture: VPC Baseline

## Overview

This project provisions one VPC in one region with two public and two private subnets across two availability zones, an internet gateway for the public subnets and a single NAT gateway for the private ones, using Terraform. It serves as the **foundation-level networking capability** for the Networking Platform (`system-02`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-02-networking-platform
    └── 02-infrastructure
        └── stage-01-foundation
            └── vpc-baseline
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

Values are the defaults in `variables.tf`. Names are built from `project_name`, whose default is `tier2-vpc-baseline`.

```
VPC  tier2-vpc-baseline-vpc  10.0.0.0/16  (DNS support on, DNS hostnames on)
│
├── Internet gateway  tier2-vpc-baseline-igw  (attached to the VPC)
│
├── Public subnets  (a public address is assigned at launch)
│   ├── tier2-vpc-baseline-public-1   10.0.1.0/24   us-east-1a
│   │   └── NAT gateway  tier2-vpc-baseline-nat
│   │       └── Elastic IP  tier2-vpc-baseline-nat-eip
│   └── tier2-vpc-baseline-public-2   10.0.2.0/24   us-east-1b
│
├── Private subnets  (no public address)
│   ├── tier2-vpc-baseline-private-1  10.0.10.0/24  us-east-1a
│   └── tier2-vpc-baseline-private-2  10.0.11.0/24  us-east-1b
│
├── Route table  tier2-vpc-baseline-public-rt
│   ├── 0.0.0.0/0  ->  internet gateway
│   └── associated with both public subnets
│
└── Route table  tier2-vpc-baseline-private-rt
    ├── 0.0.0.0/0  ->  NAT gateway
    └── associated with both private subnets
```

With the default variables the ten resource blocks of `main.tf` create fourteen resources: one VPC, one internet gateway, four subnets, one Elastic IP, one NAT gateway, two route tables and four route table associations.

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | The ten resource blocks of the network: VPC, internet gateway, public and private subnets, Elastic IP, NAT gateway, two route tables and their associations |
| `variables.tf` | Seven typed input variables, each with a description and a default: region, name prefix, VPC range, the two subnet lists, the zone list, and the switch for the test fixture |
| `outputs.tf` | Five outputs: the VPC ID, the public and private subnet IDs, the NAT gateway ID and the internet gateway ID |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the AWS provider constraint |
| `fixture.tf` | The test fixture: an image lookup, one security group and three instances. Created only when `enable_test_fixture` is true. Not part of what the project provides |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

---

## Resource Architecture

```
aws_vpc.main
│
├── aws_internet_gateway.main
│   └── aws_route_table.public ── aws_route_table_association.public[0..1]
│
├── aws_subnet.public[0..1]
│   └── aws_nat_gateway.main   (in public[0]; also needs aws_eip.nat,
│       │                       and waits for the internet gateway)
│       └── aws_route_table.private ── aws_route_table_association.private[0..1]
│
├── aws_subnet.private[0..1]
│
└── aws_eip.nat
```

### `aws_vpc`

| Attribute | Value |
|---|---|
| `cidr_block` | `var.vpc_cidr`, default `10.0.0.0/16` |
| `enable_dns_support` | `true` |
| `enable_dns_hostnames` | `true` |
| `Name` tag | `<project_name>-vpc` |

### `aws_internet_gateway`

| Attribute | Value |
|---|---|
| `vpc_id` | The VPC |
| `Name` tag | `<project_name>-igw` |

### `aws_subnet` (public and private)

| Attribute | Public | Private |
|---|---|---|
| `count` | One per entry of `var.public_subnet_cidrs`, default two | One per entry of `var.private_subnet_cidrs`, default two |
| `cidr_block` | Entry N of `var.public_subnet_cidrs`, defaults `10.0.1.0/24` and `10.0.2.0/24` | Entry N of `var.private_subnet_cidrs`, defaults `10.0.10.0/24` and `10.0.11.0/24` |
| `availability_zone` | Entry N of `var.availability_zones`, defaults `us-east-1a` and `us-east-1b` | Entry N of `var.availability_zones` |
| `map_public_ip_on_launch` | `true` | Not set, so the provider default applies |
| Tags | `Name` `<project_name>-public-<N>`, `Type` `public` | `Name` `<project_name>-private-<N>`, `Type` `private` |
| Precondition | Fails with a message when the subnet list is longer than the zone list | Fails with a message when the subnet list is longer than the zone list |

### `aws_eip`

| Attribute | Value |
|---|---|
| `domain` | `vpc` |
| `Name` tag | `<project_name>-nat-eip` |

### `aws_nat_gateway`

| Attribute | Value |
|---|---|
| `allocation_id` | The Elastic IP |
| `subnet_id` | The first public subnet |
| `depends_on` | The internet gateway |
| `Name` tag | `<project_name>-nat` |

### `aws_route_table` (public and private)

| Attribute | Public | Private |
|---|---|---|
| `vpc_id` | The VPC | The VPC |
| `route` | `0.0.0.0/0` to the internet gateway | `0.0.0.0/0` to the NAT gateway |
| `Name` tag | `<project_name>-public-rt` | `<project_name>-private-rt` |

### `aws_route_table_association` (public and private)

| Attribute | Value |
|---|---|
| `count` | One per subnet of its tier |
| `subnet_id` | Subnet N of its tier |
| `route_table_id` | The route table of its tier |

### Test fixture (`fixture.tf`)

Created only when `enable_test_fixture` is true. With the default, none of it exists and the image lookup does not run.

| Resource | What it is |
|---|---|
| `data.aws_ami.fixture` | Looks up the most recent Amazon Linux 2023 image for x86_64 owned by Amazon |
| `aws_security_group.fixture` | No inbound rule. One outbound rule, TCP 443 to `0.0.0.0/0`, declared inside the group |
| `aws_instance.fixture_private` | One `t3.micro` in each private subnet, public address set off. Waits for the NAT gateway and the route table associations |
| `aws_instance.fixture_public` | One `t3.micro` in the first public subnet, public address set on |

The three instances have no key pair and no IAM role, and require the token form of the instance metadata service. Each runs one start-up script that asks `https://checkip.amazonaws.com` which address it is seen from and writes one line beginning with `PLAT-FIXTURE-CHECK` to its console.

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider (hashicorp/aws, region from var.aws_region, default tags)
     │  calls the Amazon EC2 API
     ▼
VPC ──► internet gateway ──► public route table ──► public subnets
 │
 ├──► Elastic IP ──► NAT gateway (first public subnet)
 │                        │
 │                        ▼
 └──► private subnets ◄── private route table
     │
     ▼
terraform.tfstate (local)  ──►  outputs: vpc_id, public_subnet_ids,
                                private_subnet_ids, nat_gateway_id,
                                internet_gateway_id
```

Traffic, as the routes declare it:

```
instance in a private subnet ──► private route table ──► NAT gateway ──► internet gateway ──► internet
instance in a public subnet  ──► public route table  ──► internet gateway ──► internet
```

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-vpc-baseline` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | `<project_name>-<role>` | Each resource in `main.tf` and `fixture.tf` |
| `Type` | `public` or `private` | The four subnets |
| `Role` | `test-fixture` | The four fixture resources |

A route table association cannot carry tags, so the four associations have none.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

Local state is enough for a single person working on a lab. It has no locking and no shared copy: two people cannot work on it safely, and a lost file means the resources must be imported or removed by hand. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply.

---

## Region

The region is the variable `aws_region`, default `us-east-1`. The default zone names belong to that region, so a different region needs different zones in the same command:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var='availability_zones=["us-west-2a","us-west-2b"]'
```
