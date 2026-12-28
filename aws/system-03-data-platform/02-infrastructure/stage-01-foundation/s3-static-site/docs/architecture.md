# Architecture: S3 Static Site

How the bucket, its website configuration, its public access block and its bucket policy are declared in Terraform, and how they relate.

---

## Overview

This project provisions one Amazon S3 general purpose bucket, turns on static website hosting for it, sets the four settings of its public access block and attaches a bucket policy that lets everyone read its objects, using Terraform. It serves as the **foundation-level static content delivery capability** for the Data Platform (`system-03`, `stage-01-foundation`).

```
Tier-1 DevOps
└── system-03-data-platform
    └── 02-infrastructure
        └── stage-01-foundation
            └── s3-static-site
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The bucket name is the variable `bucket_name`, which has no default in `variables.tf`.

```
S3 bucket  <bucket_name>
│
├── Website configuration
│   ├── index document  index.html
│   └── error document  error.html
│
├── Public access block
│   ├── block_public_acls        true
│   ├── ignore_public_acls       true
│   ├── block_public_policy      false
│   └── restrict_public_buckets  false
│
└── Bucket policy  (one statement)
    └── Allow  s3:GetObject  to  *  on  arn:aws:s3:::<bucket_name>/*

No object, no CloudFront distribution, no versioning, no access logging, no force_destroy.
```

The four resource blocks of `main.tf` create four resources: one bucket and three settings of that bucket.

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | The four resource blocks: the bucket, its website configuration, its public access block and its bucket policy |
| `variables.tf` | Three typed input variables, each with a description: the region and the value of the `Project` tag with defaults, and the bucket name without one |
| `outputs.tf` | Two outputs: the bucket name and the website endpoint |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the AWS provider constraint |
| `.terraform.lock.hcl` | The exact provider version and its checksums, written by `terraform init` |

---

## Resource Architecture

```
aws_s3_bucket.static_site
        │
        ├── aws_s3_bucket_website_configuration.static_site
        │
        └── aws_s3_bucket_public_access_block.static_site
                    │  depends_on
                    ▼
            aws_s3_bucket_policy.static_site
```

The three settings each take their `bucket` argument from the bucket's `id`, so Terraform creates the bucket first. The policy also declares `depends_on` for the public access block, so it is created after it (`main.tf`; `docs/design-decisions.md`, decision 6).

### `aws_s3_bucket`

| Attribute | Value |
|---|---|
| `bucket` | `var.bucket_name`, no default |
| `force_destroy` | Not set in `main.tf` |
| `Name` tag | `var.bucket_name` |

### `aws_s3_bucket_website_configuration`

| Attribute | Value |
|---|---|
| `bucket` | The `id` of `aws_s3_bucket.static_site` |
| `index_document`, `suffix` | `index.html` |
| `error_document`, `key` | `error.html` |
| Tags | None: the resource has no `tags` argument in `main.tf` |

### `aws_s3_bucket_public_access_block`

| Attribute | Value |
|---|---|
| `bucket` | The `id` of `aws_s3_bucket.static_site` |
| `block_public_acls` | `true` |
| `ignore_public_acls` | `true` |
| `block_public_policy` | `false` |
| `restrict_public_buckets` | `false` |

### `aws_s3_bucket_policy`

| Attribute | Value |
|---|---|
| `bucket` | The `id` of `aws_s3_bucket.static_site` |
| `policy` | Built with `jsonencode`: version `2012-10-17`, one statement |
| Statement `Sid` | `PublicReadGetObject` |
| Statement effect | `Allow` |
| Statement principal | `*` |
| Statement action | `s3:GetObject` |
| Statement resource | `arn:aws:s3:::${var.bucket_name}/*` |
| `depends_on` | `aws_s3_bucket_public_access_block.static_site` |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider (hashicorp/aws, region from var.aws_region, default tags)
     │  calls the Amazon S3 API
     ▼
bucket ──► website configuration
   │
   └────► public access block ──► bucket policy
     │
     ▼
terraform.tfstate (local)  ──►  outputs: bucket_name, website_endpoint
```

Requests, as the policy and the public access block declare them:

```
anyone  ──► GET an object        ──► allowed by the statement of the bucket policy
anyone  ──► PUT, DELETE or list  ──► no statement allows it
a public ACL on an object        ──► ignored: ignore_public_acls is true
```

The website endpoint serves only publicly readable content and answers GET and HEAD on objects; the REST API endpoint of the bucket takes all operations ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)).

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-s3-static-site` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The name of the bucket | The bucket in `main.tf` |

The bucket carries all four. The website configuration, the public access block and the policy have no `tags` argument in `main.tf` and carry none.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

Local state is enough for a single person working on a lab. It has no shared copy: two people cannot work on it safely, and a lost file means the bucket must be imported or removed by hand. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 10).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. It configures the provider, and the bucket is created in it. The Region is part of the website endpoint, which the evidence shows (`docs/evidence/s3-static-site-deployment-01.txt`, section 1, block OUTPUTS). The bucket name itself is not regional: it must be unique across all Regions of the partition ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)).

```bash
terraform plan -var="bucket_name=<your-bucket-name>" -var="aws_region=us-west-2"
```
