# Architecture: IAM Role Baseline

How the IAM role, its read-only policy and their attachment are declared in Terraform, and how they relate.

---

## Overview

This project provisions one IAM role that the Amazon EC2 service can assume, one customer managed policy with read-only EC2 permissions, and the attachment of the policy to the role, using Terraform. It serves as the **foundation-level identity capability** for the Security Platform (`system-06`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-06-security-platform
    └── 06-security
        └── stage-01-foundation
            └── iam-role-baseline
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

Values are the defaults in `variables.tf`.

```
IAM role  ec2-baseline-role
│
├── Trust policy  (who may assume the role)
│   └── Allow  sts:AssumeRole  to the service principal  ec2.amazonaws.com
│
└── Attached policy  ec2-read-only-policy  (customer managed)
    └── Allow  ec2:Describe*  on  *

No instance profile, no inline policy, no permissions boundary.
```

The three resource blocks of `main.tf` create three resources: one role, one policy and one attachment.

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | The three resource blocks: the IAM role with its trust policy, the IAM policy with its document, and the attachment |
| `variables.tf` | Four typed input variables, each with a description and a default: region, role name, policy name and the value of the `Project` tag |
| `outputs.tf` | Three outputs: the role name, the role ARN and the policy ARN |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the AWS provider constraint |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

---

## Resource Architecture

```
aws_iam_role.ec2_role ──────────────┐
                                    ├── aws_iam_role_policy_attachment.attach_policy
aws_iam_policy.ec2_read_policy ─────┘
```

The role and the policy do not refer to each other. The attachment refers to both: its `role` is the role's name and its `policy_arn` is the policy's ARN (`main.tf`).

### `aws_iam_role`

| Attribute | Value |
|---|---|
| `name` | `var.role_name`, default `ec2-baseline-role` |
| `assume_role_policy` | Built with `jsonencode`: version `2012-10-17`, one statement |
| Statement effect | `Allow` |
| Statement principal | Service `ec2.amazonaws.com` |
| Statement action | `sts:AssumeRole` |
| `Name` tag | `var.role_name` |

### `aws_iam_policy`

| Attribute | Value |
|---|---|
| `name` | `var.policy_name`, default `ec2-read-only-policy` |
| `description` | `Read-only access to EC2 resources` |
| `policy` | Built with `jsonencode`: version `2012-10-17`, one statement |
| Statement effect | `Allow` |
| Statement action | `ec2:Describe*` |
| Statement resource | `*` |
| `Name` tag | `var.policy_name` |

### `aws_iam_role_policy_attachment`

| Attribute | Value |
|---|---|
| `role` | The name of `aws_iam_role.ec2_role` |
| `policy_arn` | The ARN of `aws_iam_policy.ec2_read_policy` |
| Tags | None: the resource has no `tags` argument in `main.tf` |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider (hashicorp/aws, region from var.aws_region, default tags)
     │  calls the IAM API
     ▼
IAM role ─────────────┐
                      ├──► attachment
IAM policy ───────────┘
     │
     ▼
terraform.tfstate (local)  ──►  outputs: iam_role_name, iam_role_arn, policy_arn
```

Permissions, as the two policies declare them:

```
EC2 service ──► sts:AssumeRole on the role ──► allowed by the trust policy
the role    ──► ec2:Describe* on *         ──► allowed by the attached policy
the role    ──► any other action           ──► no statement allows it
```

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-iam-role-baseline` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The IAM name of the resource | The role and the policy in `main.tf` |

The role and the policy carry all four. The attachment carries none (`main.tf`).

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

Local state is enough for a single person working on a lab. It has no shared copy: two people cannot work on it safely, and a lost file means the resources must be imported or removed by hand. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 8).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. It configures the provider. The role and the policy themselves are not created in a region: their ARNs have an empty region field, which the evidence shows (`docs/evidence/iam-role-baseline-deployment-01.txt`, section 1, block OUTPUTS).

```bash
terraform plan -var="aws_region=us-west-2"
```
