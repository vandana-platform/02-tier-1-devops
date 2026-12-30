# Architecture: EC2 Terraform Instance

How the instance and its security group are declared in Terraform, what they read from the account, and how they relate.

---

## Overview

This project provisions one Amazon EC2 instance and one security group for it, using Terraform. Both go into the default VPC of the Region, which the code reads and does not create. It serves as the **foundation-level compute capability** for the Application Platform (`system-01`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-01-application-platform
    └── 02-infrastructure
        └── stage-01-foundation
            └── ec2-terraform-instance
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The values below are the defaults of `variables.tf` and the values written in `main.tf`.

```
Default VPC of the Region  (read, not created)
│
├── Security group  tier2-ec2-terraform-instance-sg
│   ├── inbound   no rule
│   └── outbound  all protocols, all ports, to 0.0.0.0/0
│
└── EC2 instance  tier2-ec2-terraform-instance
    ├── type              t3.micro
    ├── image             newest al2023-ami-2023.*-kernel-6.18-x86_64, owner amazon  (read)
    ├── metadata service  enabled, token required
    ├── root volume       gp3, encrypted
    └── startup script    one line to the console at the first boot

Not declared: a subnet, a key pair, an instance profile, a public address,
the CPU credit option, the metadata hop limit, the size of the root volume.
```

What is not declared is supplied by the image, the subnet or the account, or is left out on purpose (`docs/design-decisions.md`, decisions 1, 2, 4, 5, 6 and 7).

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | Two data sources, for the default VPC and the image, and the two resource blocks: the security group and the instance with its startup script |
| `variables.tf` | Three typed input variables, each with a description and a default: the region, the project name and the instance type |
| `outputs.tf` | Two outputs: the instance ID and the public IPv4 address |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the AWS provider constraint |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

---

## Resource Architecture

```
data.aws_vpc.default          data.aws_ami.amazon_linux
        │                              │
        ▼                              │
aws_security_group.ec2_security_group  │
        │                              │
        └──────────────┬───────────────┘
                       ▼
          aws_instance.ec2_instance
```

`main.tf` takes the VPC of the security group from the `id` of the first data source, the image of the instance from the `id` of the second, and the security group of the instance from the group's `id`. So Terraform reads both data sources, creates the group, and then the instance. The instance does not name the VPC: it is in the default VPC because no subnet is given, and the group it uses is in the same one.

### `aws_security_group`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-sg` added, default `tier2-ec2-terraform-instance-sg` |
| `description` | `No inbound rule. All outbound traffic is allowed` |
| `vpc_id` | The `id` of `data.aws_vpc.default` |
| `ingress` | An empty list |
| `egress` | One rule: protocol `-1`, ports 0 to 0, to `0.0.0.0/0` |
| `Name` tag | The name of the group |

### `aws_instance`

| Attribute | Value |
|---|---|
| `ami` | The `id` of `data.aws_ami.amazon_linux` |
| `instance_type` | `var.instance_type`, default `t3.micro` |
| `vpc_security_group_ids` | The `id` of `aws_security_group.ec2_security_group` |
| `metadata_options` | `http_endpoint` is `enabled`, `http_tokens` is `required` |
| `root_block_device` | `volume_type` is `gp3`, `encrypted` is `true` |
| `user_data` | A shell script that writes one line with the label `EC2-STARTUP-CHECK` to the console |
| `Name` tag | `var.project_name` |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider (hashicorp/aws, region from var.aws_region, default tags)
     │  reads the default VPC and the newest image
     │  then calls the Amazon EC2 API
     ▼
security group ──► instance
     │
     ▼
terraform.tfstate (local)  ──►  outputs: instance_id, public_ip
```

What the instance does at its first boot, as written in `user_data` in `main.tf`:

```
first boot
   ├── reads its own operating system name and version
   ├── asks the EC2 endpoint of the Region over HTTPS, up to 30 times
   ├── asks its metadata service once, without a token
   └── writes one line to the console:
       EC2-STARTUP-CHECK os=... https_status=... metadata_v1_status=... attempts=...
```

The line holds status codes and no address. It is read from outside with the AWS CLI, so nobody has to log in to the instance.

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-ec2-terraform-instance` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The project name for the instance, with `-sg` for the group | Each resource in `main.tf` |

The instance and the security group carry all four. The provider applies the default tags to the root volume as well, and the tags of the instance not ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)), so the root volume carries three and has no `Name`.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

Local state is enough for a single person working on a lab. It has no shared copy: two people cannot work on it safely, and a lost file means the instance and the group must be imported or removed by hand. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 10).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. It configures the provider, so the default VPC and the image are looked up in it, and the startup script asks the EC2 endpoint of the same Region. No image ID is written in the code, so nothing else has to change. The Region you name needs a default VPC of its own.

```bash
terraform plan -var="aws_region=us-west-2"
```
