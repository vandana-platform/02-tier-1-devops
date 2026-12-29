# Architecture: S3 Bucket Baseline

How the bucket, its versioning and its public access block are declared in Terraform, and how they relate.

---

## Overview

This project provisions one Amazon S3 general purpose bucket, enables versioning on it and sets all four settings of its public access block, using Terraform. It serves as the **foundation-level storage capability** for the Application Platform (`system-01`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-01-application-platform
    └── 02-infrastructure
        └── stage-01-foundation
            └── s3-bucket-baseline
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The values below are the defaults of `variables.tf` and the values written in `main.tf`.

```
S3 bucket  plat-tier2-s3-bucket-baseline-01
│
├── Versioning
│   └── status  Enabled
│
└── Public access block
    ├── block_public_acls        true
    ├── block_public_policy      true
    ├── ignore_public_acls       true
    └── restrict_public_buckets  true

Not declared: an encryption setting, a bucket policy, an ACL, a lifecycle rule,
access logging, an object, force_destroy.
```

The three resource blocks of `main.tf` create three resources: one bucket and two settings of that bucket. What is not declared is a choice of its own (`docs/design-decisions.md`, decisions 3, 4, 7 and 11).

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | The three resource blocks: the bucket, its versioning and its public access block |
| `variables.tf` | Three typed input variables, each with a description and a default: the region, the value of the `Project` tag and the bucket name |
| `outputs.tf` | One output: the bucket name |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the AWS provider constraint |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

---

## Resource Architecture

```
aws_s3_bucket.platform_baseline_bucket
        │
        ├── aws_s3_bucket_versioning.platform_baseline_bucket
        │
        └── aws_s3_bucket_public_access_block.platform_baseline_bucket
```

Both settings take their `bucket` argument from the bucket's `id` in `main.tf`, so Terraform creates the bucket first. Neither setting refers to the other, so `main.tf` gives them no order between themselves.

### `aws_s3_bucket`

| Attribute | Value |
|---|---|
| `bucket` | `var.bucket_name`, default `plat-tier2-s3-bucket-baseline-01` |
| `Name` tag | `var.bucket_name` |
| `force_destroy` | Not set in `main.tf` |

### `aws_s3_bucket_versioning`

| Attribute | Value |
|---|---|
| `bucket` | The `id` of `aws_s3_bucket.platform_baseline_bucket` |
| `versioning_configuration`, `status` | `Enabled` |
| Tags | None: the resource has no `tags` argument in `main.tf` |

### `aws_s3_bucket_public_access_block`

| Attribute | Value |
|---|---|
| `bucket` | The `id` of `aws_s3_bucket.platform_baseline_bucket` |
| `block_public_acls` | `true` |
| `block_public_policy` | `true` |
| `ignore_public_acls` | `true` |
| `restrict_public_buckets` | `true` |
| Tags | None: the resource has no `tags` argument in `main.tf` |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider (hashicorp/aws, region from var.aws_region, default tags)
     │  calls the Amazon S3 API
     ▼
bucket ──► versioning
   │
   └────► public access block
     │
     ▼
terraform.tfstate (local)  ──►  output: s3_bucket_name
```

An object's life in a bucket with versioning enabled, which is what the second resource adds:

```
upload            ──► version 1, the current version
upload again      ──► version 2 is current, version 1 is kept
delete, no ID     ──► a delete marker is current, both versions are kept
delete the marker ──► version 2 is current again
delete by ID      ──► that version is gone for good
```

The five lines follow [Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html) and [Deleting Amazon S3 objects](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjects.html).

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-s3-bucket-baseline` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The name of the bucket | The bucket in `main.tf` |

The bucket carries all four. The versioning and the public access block have no `tags` argument in `main.tf` and carry none.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

Local state is enough for a single person working on a lab. It has no shared copy: two people cannot work on it safely, and a lost file means the bucket must be imported or removed by hand. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 9).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. It configures the provider, and the bucket is created in it. The bucket name itself is not regional: it must be unique across all AWS accounts in all Regions of the partition ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)).

```bash
terraform plan -var="bucket_name=<your-bucket-name>" -var="aws_region=us-west-2"
```
