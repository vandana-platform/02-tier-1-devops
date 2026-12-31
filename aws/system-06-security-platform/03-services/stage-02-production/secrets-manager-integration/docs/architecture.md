# Architecture: Secrets Manager Integration

How the secret, its value, the role that may read it and the instance profile are declared in Terraform, where the password exists and where it does not, and how the parts relate.

---

## Overview

This project provisions one secret in AWS Secrets Manager and one IAM role for Amazon EC2 that may read it, using Terraform. It serves as the **production-stage secret storage capability** for the Security Platform (`system-06`, `stage-02-production`).

```
Tier-1 DevOps
└── system-06-security-platform
    └── 03-services
        └── stage-02-production
            └── secrets-manager-integration
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The values below are the defaults of `variables.tf` and the values written in `main.tf` and `fixture.tf`. `P` stands for `tier2-secrets-manager-integration`.

```
AWS Secrets Manager
└── Secret  P-db-credentials
    ├── key              not named, so the AWS managed key aws/secretsmanager
    ├── recovery window  0 days
    └── Version          JSON with username and password, written once (version number 1)
                         ▲
                         │ write-only argument, nothing stored
Ephemeral password       │ 20 characters, exists only while Terraform runs

IAM
├── Role  P-consumer-role
│   └── trust            ec2.amazonaws.com, sts:AssumeRole
├── Policy  P-secret-read
│   └── one statement    secretsmanager:GetSecretValue on the ARN of the secret
├── Attachment           the policy on the role
└── Instance profile     P-consumer-profile, holds the role

Test fixture, only when enable_test_fixture is true
├── Security group  P-fixture-sg
│   ├── inbound   no rule
│   └── outbound  TCP 443 to 0.0.0.0/0
└── Instance  P-fixture  t3.micro, instance profile P-consumer-profile

Not declared: a customer managed key, a resource policy, rotation, a replica,
a VPC endpoint, a database that uses the password.
```

What is not declared is left to the default of the service, or is left out on purpose (`docs/design-decisions.md`, decisions 3, 5 and 6).

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | The ephemeral password and the six resource blocks: the secret, its version, the role, the policy, the attachment and the instance profile |
| `fixture.tf` | The test fixture: four lookups, one security group and one instance. Created only when `enable_test_fixture` is true. Not part of what the project provides |
| `variables.tf` | Five typed input variables, each with a description and a default. The recovery window has a validation |
| `outputs.tf` | Four outputs: the name and the ARN of the secret and of the role. None holds the password |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the constraints of the two providers |
| `.terraform.lock.hcl` | The exact provider versions and their checksums, written by `terraform init` |

---

## Resource Architecture

```
ephemeral.random_password.db_password
              │ (value, not stored)
              ▼
aws_secretsmanager_secret_version.db_credentials
              ▲
              │ id
aws_secretsmanager_secret.db_credentials ──► arn ──► aws_iam_policy.secret_read
                                                              │
aws_iam_role.secret_consumer ──┬──────────────────────────────┤
              │                │                              ▼
              │                └──► aws_iam_role_policy_attachment.secret_read
              ▼
aws_iam_instance_profile.secret_consumer ──► aws_instance.fixture[0]  (only for a test)
```

The policy refers to the ARN of the secret, so the secret exists before the policy. The version refers to the secret and to the ephemeral password. The instance of the test fixture waits, by `depends_on`, for the attachment and the version.

### `aws_secretsmanager_secret`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-db-credentials` added |
| `description` | Database credentials managed by Terraform, with the project name |
| `recovery_window_in_days` | `var.secret_recovery_window_days`, default 0 |
| `Name` tag | The name of the secret |

### `aws_secretsmanager_secret_version`

| Attribute | Value |
|---|---|
| `secret_id` | The `id` of the secret |
| `secret_string_wo` | JSON with `username` from `var.db_username` and `password` from the ephemeral `random_password`. Write-only |
| `secret_string_wo_version` | 1. Raising it writes a new value |

The password comes from `ephemeral "random_password" "db_password"`: `length` 20, `special` true and a list of allowed special characters.

### `aws_iam_role`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-consumer-role` added |
| `assume_role_policy` | One statement: `Allow`, `sts:AssumeRole`, service `ec2.amazonaws.com` |
| `Name` tag | The name of the role |

### `aws_iam_policy`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-secret-read` added |
| `policy` | One statement: `Allow`, `secretsmanager:GetSecretValue`, on the `arn` of the secret |
| `Name` tag | The name of the policy |

### `aws_iam_role_policy_attachment`

| Attribute | Value |
|---|---|
| `role` | The `name` of the role |
| `policy_arn` | The `arn` of the policy |

### `aws_iam_instance_profile`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-consumer-profile` added |
| `role` | The `name` of the role |
| `Name` tag | The name of the instance profile |

### Test fixture (`fixture.tf`)

Created only when `enable_test_fixture` is true. With the default, none of it exists and its lookups do not run.

| Attribute | Value |
|---|---|
| Lookups | The default VPC, the standard zones, the default subnet of the first zone by name, and the newest image named `al2023-ami-2023.*-kernel-6.18-x86_64` |
| `aws_security_group.fixture` | In: `ingress = []`, no rule. Out: TCP port 443 to `0.0.0.0/0` |
| `aws_instance.fixture` | One `t3.micro` with a public address and the instance profile. No key pair, metadata token required, root volume gp3 and encrypted |
| `user_data` | A script that asks for the secret, then for one it has no permission for, and writes one line without any value to the console |
| `Role` tag | `test-fixture`, on both |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
random provider ──► password in memory ──► AWS provider ──► AWS Secrets Manager (encrypted)
                                                │
                                                ├──► IAM: role, policy, attachment, instance profile
                                                ▼
                    terraform.tfstate (local, without the password)  ──►  outputs:
                    secret_arn, secret_name, consumer_role_arn, consumer_role_name
```

The way of one read, with the test fixture on:

```
startup script on the instance
     │  temporary credentials of the role, through the instance profile
     ▼
HTTPS to AWS Secrets Manager, over the internet
     │  IAM: is GetSecretValue on this ARN allowed?
     ├── this secret      ──►  answered; the script keeps the version label only
     └── another secret   ──►  AccessDeniedException
     ▼
one line on the console: SECRET-FIXTURE read=... label=... another_secret=... attempts=...
```

An application on an instance gets temporary credentials of the role through the instance profile ([Use an IAM role to grant permissions to applications running on Amazon EC2 instances](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-ec2.html)).

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-secrets-manager-integration` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The name of the resource | Each taggable resource in `main.tf` and `fixture.tf` |
| `Role` | `test-fixture` | The security group and the instance in `fixture.tf` |

The version of the secret and the attachment carry no tag. The root volume of the instance gets the default tags and no `Name`: the tags written on an instance apply to the instance and not to its disks ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)).

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

The state does not hold the password, because the password is ephemeral and its argument is write-only (`docs/design-decisions.md`, decision 1). It still holds the account number, the ARNs and the policy texts, so it stays private. Local state is enough for one person and a lab. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 10).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. The secret exists in this Region only, because the code declares no replica. The role, the policy and the instance profile are IAM resources and carry no Region in their ARN. The test fixture looks up its network and its image in the Region you name, and needs a default VPC there.

```bash
terraform plan -var="aws_region=us-west-2"
```
