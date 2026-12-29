# S3 Bucket Baseline

Provisions one Amazon S3 general purpose bucket with versioning enabled and all public access blocked, using Terraform as part of the **Application Platform infrastructure foundation**.

The purpose of this project is to demonstrate how a private, recoverable storage baseline can be provisioned using **Infrastructure as Code (IaC)**, and proven by inspection, by an object that is overwritten, deleted and brought back, and by an anonymous read that is refused.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-01: Application Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level storage capability** for the Application Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_s3_bucket` | General purpose bucket named by `var.bucket_name`, with the tag `Name` |
| `aws_s3_bucket_versioning` | Versioning of the bucket, status `Enabled` |
| `aws_s3_bucket_public_access_block` | The four Block Public Access settings of the bucket, all `true` |

The code declares no encryption setting and no bucket policy, and says why (`docs/design-decisions.md`, decisions 3 and 4). It uploads no object: the bucket is empty after the apply.

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| A bucket name | Unique across all AWS accounts of the partition, 3 to 63 characters | [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html) |

---

## Project Structure

```
s3-bucket-baseline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # Bucket, versioning and public access block
├── outputs.tf           # Output value (bucket name)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region the provider is configured with, and the Region of the bucket |
| `project_name` | `string` | `tier2-s3-bucket-baseline` | Value of the `Project` tag on every taggable resource |
| `bucket_name` | `string` | `plat-tier2-s3-bucket-baseline-01` | Name of the bucket and value of its `Name` tag. Give your own: a bucket name can be in use only once |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -var="bucket_name=<your-bucket-name>" -out=s3-bucket-baseline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply s3-bucket-baseline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy -var="bucket_name=<your-bucket-name>"
```

> Every version of an object is stored and charged as a whole object ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)), so an overwritten or deleted object goes on costing storage. Empty the bucket first, versions and delete markers included: a destroy of a bucket that still holds any of them stops (`docs/design-decisions.md`, decision 7). Destroy in the same sitting and confirm the cleanup as step 10 of `docs/setup-guide.md` does.

---

## Outputs

After a successful `terraform apply`, the following value is returned:

| Output | Description |
|---|---|
| `s3_bucket_name` | The name of the bucket |

Output of deployment-01, placed by script from the evidence file. The bucket name is the default of `variables.tf` and is not masked:

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
s3_bucket_name = "plat-tier2-s3-bucket-baseline-01"
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, recorded in `docs/evidence/s3-bucket-baseline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 3 added | Done | Section 1, block APPLY |
| I1: the bucket is in the Region `us-east-1` | PASS | Section 2, block I1 |
| I2: all four public access block settings of the bucket are true | PASS | Section 2, block I2 |
| I3: the versioning status is `Enabled` | PASS | Section 2, block I3 |
| I4: the default encryption is `AES256`, which the code does not declare | PASS | Section 2, block I4 |
| I5: the bucket carries exactly the four tags | PASS | Section 2, block I5 |
| I6: the bucket has no bucket policy | PASS | Section 2, block I6 |
| B1: an uploaded object is read back byte for byte | PASS | Section 3, block B1 |
| B2: after an overwrite the first version is still read by its version ID | PASS | Section 3, block B2 |
| B3: a deleted object is read again once its delete marker is removed | PASS | Section 3, block B3 |
| B4: a read with no credentials is refused, status 403, `AccessDenied` | PASS | Section 3, block B4 |
| Destroy: both versions of the test object removed, then the same 3 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the bucket is absent and no bucket of the account carries the project's tag | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**`BucketAlreadyExists` when the bucket is created**

The name is taken, and it can be taken by an account you cannot see. See section 3 of `docs/troubleshooting.md`.

**An object cannot be read right after versioning was enabled**

Enabling versioning for the first time takes time to reach all of Amazon S3. See section 4 of `docs/troubleshooting.md`.

**`BucketNotEmpty` at the destroy**

The bucket still holds a version or a delete marker, and the code has no `force_destroy`. See section 6 of `docs/troubleshooting.md`.

**The documents named resources the code did not create**

This happened in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- Amazon S3 versioning: version IDs, delete markers, and how a deleted object comes back
- The four Block Public Access settings, and what each one stops
- Telling a setting the code declares from a default the service applies, and proving both
- Declaring bucket settings as resources of their own with version 5 of the AWS provider
- Emptying a versioned bucket before a destroy, and verifying a cleanup via the AWS CLI
