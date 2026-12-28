# S3 Static Site

Provisions an Amazon S3 bucket configured for static website hosting, its public access block and a bucket policy that lets everyone read its objects, using Terraform as part of the **Data Platform infrastructure foundation**.

The purpose of this project is to demonstrate how object storage can serve static content over HTTP using **Infrastructure as Code (IaC)**, with every public permission named in the code, and proven by inspection and by anonymous requests that visitors can read the site and can neither write to the bucket nor list it.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-03: Data Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level static content delivery capability** for the Data Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_s3_bucket` | General purpose bucket named by `var.bucket_name`, with the tag `Name` |
| `aws_s3_bucket_website_configuration` | Static website hosting with the index document `index.html` and the error document `error.html` |
| `aws_s3_bucket_public_access_block` | The four settings of the bucket: the two for ACLs on, the two for policies off |
| `aws_s3_bucket_policy` | One statement that allows `s3:GetObject` to everyone on every object of the bucket |

The code uploads no object: the site is empty after the apply (`docs/design-decisions.md`, decision 12). While the bucket exists, anyone can read what is put into it (decisions 2, 3 and 4).

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| A bucket name | Unique across all AWS accounts, 3 to 63 characters | [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html) |

---

## Project Structure

```
s3-static-site/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # Bucket, website configuration, public access block and bucket policy
├── outputs.tf           # Output values (bucket name, website endpoint)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region the provider is configured with, and the Region of the bucket |
| `project_name` | `string` | `tier2-s3-static-site` | Value of the `Project` tag on every taggable resource |
| `bucket_name` | `string` | None, required | Name of the bucket, value of its `Name` tag and part of the policy's resource |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -var="bucket_name=<your-bucket-name>" -out=s3-static-site-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply s3-static-site-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy -var="bucket_name=<your-bucket-name>"
```

> A bucket is charged for storage and for requests ([Amazon S3 pricing](https://aws.amazon.com/s3/pricing/)), and in general the bucket owner is billed for requests answered with 200 or with a 4XX error ([Billing for Amazon S3 error responses](https://docs.aws.amazon.com/AmazonS3/latest/userguide/ErrorCodeBilling.html)). For this public bucket that includes the reads of strangers and their 404s, which the error document answers. A request refused with `AccessDenied` (403) that comes from outside the owner's account or organization is not charged. Empty the bucket first: a destroy of a bucket that still holds an object stops (`docs/design-decisions.md`, decision 12). Destroy in the same sitting and confirm the cleanup as step 11 of `docs/setup-guide.md` does.

---

## Outputs

After a successful `terraform apply`, the following values are returned:

| Output | Description |
|---|---|
| `bucket_name` | The name of the bucket |
| `website_endpoint` | The website endpoint of the bucket, without the scheme |

Output of deployment-01, placed by script from the evidence file. The bucket name is the one the deployment was given and is not masked:

<!-- evidence: s3-static-site-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
bucket_name = "plat-tier2-s3-static-site-01"
website_endpoint = "plat-tier2-s3-static-site-01.s3-website-us-east-1.amazonaws.com"
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, recorded in `docs/evidence/s3-static-site-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 4 added | Done | Section 1, block APPLY |
| Test fixture: two objects of 71 bytes uploaded, and nothing else in the bucket | Done | Section 1, block FIXTURE |
| I1: the website configuration names `index.html` and `error.html` | PASS | Section 2, block I1 |
| I2: the bucket policy has one statement: `Allow`, everyone, `s3:GetObject`, the objects of this bucket | PASS | Section 2, block I2 |
| I3: the two ACL settings of the public access block are true, the two policy settings false | PASS | Section 2, block I3 |
| I4: Amazon S3 reports the bucket's policy status as public | PASS | Section 2, block I4 |
| I5: the bucket carries exactly the four tags | PASS | Section 2, block I5 |
| B1: an anonymous GET of `/` at the website endpoint returns the index document, status 200 | PASS | Section 3, block B1 |
| B2: an anonymous GET of a missing key returns the error document, status 404 | PASS | Section 3, block B2 |
| B3: an anonymous PUT at the REST endpoint is refused, status 403, `AccessDenied` | PASS | Section 3, block B3 |
| B4: an anonymous listing at the REST endpoint is refused, status 403, `AccessDenied` | PASS | Section 3, block B4 |
| Destroy: the two objects removed, then the same 4 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the bucket is absent and no bucket of the account carries the project's tag | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 8 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**`BucketAlreadyExists` when the bucket is created**

The name is taken, in this account or in any other. Bucket names share one namespace. See section 3 of `docs/troubleshooting.md`.

**The bucket policy is rejected, or the site answers 403**

A Block Public Access setting of the bucket or of the account stands in the way. See section 4 of `docs/troubleshooting.md`.

**`BucketNotEmpty` at the destroy**

The bucket still holds an object, and the code has no `force_destroy`. See section 6 of `docs/troubleshooting.md`.

**All four public access settings were off in the code as it was found**

This happened in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- Amazon S3 static website hosting: the website endpoint, the index document and the error document
- The four Block Public Access settings, and which of them a public bucket policy needs off
- A bucket policy that opens reading and nothing else, and how to prove both halves with anonymous requests
- An explicit `depends_on` where Terraform cannot see the order by itself
- Applying a saved plan so that the public statement that was reviewed is the one that is attached
- Emptying a bucket before a destroy, and verifying a cleanup via the AWS CLI
