# Architecture: RDS PostgreSQL Baseline

How the network, the two security groups, the parameter group and the database are declared in Terraform, who can reach the database, and where its password is.

---

## Overview

This project provisions one PostgreSQL database on Amazon RDS in a private network of its own, using Terraform. It serves as the **foundation-stage relational database capability** for the Data Platform (`system-03`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-03-data-platform
    └── 02-infrastructure
        └── stage-01-foundation
            └── rds-postgres-baseline
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The values below are the defaults of `variables.tf` and the values written in `main.tf` and `fixture.tf`. `P` stands for `tier2-rds-postgres-baseline`.

```
VPC  P-vpc  10.0.0.0/16, DNS resolution and DNS host names on
├── Subnet  P-private-a  10.0.1.0/24  us-east-1a
├── Subnet  P-private-b  10.0.2.0/24  us-east-1b
├── Security group  P-client-sg      in: no rule            out: TCP 5432 to the VPC
└── Security group  P-rds-sg         in: TCP 5432 from P-client-sg      out: no rule

Amazon RDS
├── DB subnet group     P-subnet-group   both subnets
├── DB parameter group  P-pg             postgres16, rds.accepted_password_auth_method = scram
└── DB instance         P-db             PostgreSQL 16, db.t3.micro, one zone, not public
    ├── storage     20 GiB gp3, encrypted, AWS managed key aws/rds
    ├── backups     1 day, deleted with the instance, no final snapshot
    └── password    made by RDS ──► a secret in AWS Secrets Manager

Test fixture, only when enable_test_fixture is true
├── Security group  P-fixture-sg     in: no rule            out: TCP 443 to the VPC
├── Security group  P-endpoint-sg    in: TCP 443 from P-fixture-sg      out: no rule
├── VPC endpoint    P-secretsmanager-endpoint, in private-a, one secret only
├── Role, inline policy and instance profile: may read this one secret
└── Instance        P-fixture  t3.micro in private-a, no public address

Not declared: an internet gateway, a NAT gateway, a route table, a second zone for
the database, a read replica, a customer managed key, a database user besides the
master user.
```

What is not declared is left to the default of the service, or is left out on purpose (`docs/design-decisions.md`, decisions 2, 5, 6 and 7).

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | The eight resources of the project: the VPC, two subnets, the subnet group, two security groups, the parameter group and the database |
| `fixture.tf` | The test fixture: the image lookup, two security groups, one endpoint, one role with its policy and profile, and one instance. Created only when `enable_test_fixture` is true. Not part of what the project provides |
| `variables.tf` | Four typed input variables, each with a description and a default. None is a password |
| `outputs.tf` | Six outputs. None holds the password; one names the secret that does |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the constraint of the AWS provider |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

The folder `certs/` holds one file that is no Terraform code: the public root certificate of RDS in `us-east-1`, which the test fixture uses to verify the server.

---

## Resource Architecture

```
aws_vpc.main
 ├──► aws_subnet.private_a ──┐
 ├──► aws_subnet.private_b ──┴──► aws_db_subnet_group.main ──────┐
 ├──► aws_security_group.client ──► aws_security_group.rds ──────┤
 │                                                               ▼
 │        aws_db_parameter_group.main ─────────────► aws_db_instance.main
 │                                                               │
 │                                        the ARN of the secret  │
 └──► fixture.tf: endpoint, role and policy, instance  ◄─────────┘   (only for a test)
```

The database refers to the subnet group, its security group and the parameter group, so all three exist before it. The rule of the database's group refers to the client group. The endpoint and the policy of the test fixture refer to the ARN of the secret, so they wait for the database.

### `aws_vpc`

| Attribute | Value |
|---|---|
| `cidr_block` | `10.0.0.0/16` |
| `enable_dns_support`, `enable_dns_hostnames` | `true`, both |
| `Name` tag | `var.project_name` with `-vpc` added |

### `aws_subnet`

| Attribute | `private_a` | `private_b` |
|---|---|---|
| `cidr_block` | `10.0.1.0/24` | `10.0.2.0/24` |
| `availability_zone` | `var.aws_region` with `a` added | `var.aws_region` with `b` added |
| Route table | The main one of the VPC, which has the local route only | The same |

### `aws_db_subnet_group`

| Attribute | Value |
|---|---|
| `name` | `var.project_name` with `-subnet-group` added |
| `subnet_ids` | Both private subnets |

### `aws_security_group`

| Attribute | `client` | `rds` |
|---|---|---|
| `ingress` | `[]`, no rule | TCP port 5432, from the group `client` |
| `egress` | TCP port 5432, to the address range of the VPC | `[]`, no rule |
| Carried by | Whatever may talk to the database | The database |

### `aws_db_parameter_group`

| Attribute | Value |
|---|---|
| `family` | `postgres16` |
| `parameter` | `rds.accepted_password_auth_method` = `scram`. Nothing else is set |

### `aws_db_instance`

| Attribute | Value |
|---|---|
| `engine`, `engine_version` | `postgres`, `16`, with `auto_minor_version_upgrade` = `true` |
| `instance_class` | `db.t3.micro` |
| `allocated_storage`, `storage_type`, `storage_encrypted` | 20, `gp3`, `true`. No key is named |
| `db_name`, `username` | `appdb`, `var.db_username` |
| `manage_master_user_password` | `true`: RDS makes the password |
| `publicly_accessible`, `multi_az` | `false`, both |
| `backup_retention_period`, `delete_automated_backups` | 1, `true` |
| `skip_final_snapshot`, `deletion_protection` | `true`, `false` |

### Test fixture (`fixture.tf`)

Created only when `enable_test_fixture` is true. With the default, none of it exists and its image lookup does not run.

| Attribute | Value |
|---|---|
| Lookup | The newest image named `al2023-ami-2023.*-kernel-6.18-x86_64` |
| `aws_security_group.fixture` | In: no rule. Out: TCP port 443 to the address range of the VPC |
| `aws_security_group.endpoint` | In: TCP port 443 from the group `fixture`. Out: no rule |
| `aws_vpc_endpoint.secretsmanager` | Interface endpoint in `private_a`, private name on. Its policy allows `secretsmanager:GetSecretValue` on this one secret |
| `aws_iam_role.fixture`, `aws_iam_role_policy.fixture`, `aws_iam_instance_profile.fixture` | For Amazon EC2 only. The policy allows the same one action on the same one secret |
| `aws_instance.fixture` | One `t3.micro` with the groups `client` and `fixture`. No public address, no key pair, metadata token required, root volume gp3 and encrypted |
| `user_data` | A Python program that checks the network, asks for an open connection, verifies the certificate, logs in and tries a wrong password. It writes one line of fixed words and codes to the console |
| `Role` tag | `test-fixture`, on all that take tags |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider ──► VPC, subnets, groups ──► Amazon RDS: the database
     │                                         │  makes the password itself
     │                                         ▼
     │                                    AWS Secrets Manager: the secret
     ▼
terraform.tfstate (local, without a password)  ──►  outputs:
vpc_id, db_instance_id, db_endpoint, db_port, db_subnet_group_name, db_master_secret_arn
```

The way of one login, with the test fixture on:

```
program on the instance in private-a
     │  1. name of the database ──► an address inside 10.0.0.0/16
     │  2. HTTPS through the VPC endpoint ──► the secret, under the role of the instance
     ▼
TCP 5432, allowed by P-client-sg (out) and P-rds-sg (in)
     ├── without encryption    ──►  refused
     └── TLS, certificate verified against certs/
              ├── the password of the secret  ──►  logged in with SCRAM-SHA-256
              └── a wrong password            ──►  refused
     ▼
one line on the console: DB-FIXTURE address=... plain=... tls=... login=... wrong=...
```

No packet of this leaves the VPC through an internet gateway, because there is none. An interface endpoint puts a network interface with a private address into the subnet ([Access an AWS service using an interface VPC endpoint](https://docs.aws.amazon.com/vpc/latest/privatelink/create-interface-endpoint.html)).

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-rds-postgres-baseline` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The name of the resource | Each taggable resource in `main.tf` and `fixture.tf` |
| `Role` | `test-fixture` | The taggable resources in `fixture.tf` |

The secret does not carry these tags: RDS makes it, and Terraform does not know it as a resource. The root volume of the instance gets the default tags and no `Name`, and the inline policy of the role takes no tags.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

The state does not hold the password, because Terraform never gets it (`docs/design-decisions.md`, decision 1). It still holds the account number, the endpoint and the ARN of the secret, so it stays private. Local state is enough for one person and a lab. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 11).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. The two subnets use its zones a and b, so a Region without a zone of that name needs a change in `main.tf`. The certificate in `certs/` belongs to `us-east-1`; the test fixture needs that of another Region there, the database itself does not.

```bash
terraform plan -var="aws_region=us-west-2"
```
