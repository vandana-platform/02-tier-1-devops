# Design Decisions: S3 Bucket Baseline

This document records the key design decisions made during the implementation of the S3 Bucket Baseline module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. Versioning Enabled

**Decision:** `main.tf` sets the versioning status of the bucket to `Enabled` with the resource `aws_s3_bucket_versioning`.

**Rationale:**
- With versioning on, an overwrite adds a new version and keeps the old one, and a delete puts a delete marker in place of removing the object ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). A mistake in either can be taken back.
- A bucket is unversioned by default ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)), so this protection exists only because the code asks for it.
- In deployment-01 the status read back as `Enabled` (evidence section 2, block I3). After an overwrite the first version was still read by its version ID (evidence section 3, block B2), and after a delete the object came back when its delete marker was deleted (evidence section 3, block B3).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| An overwrite or a delete by mistake can be undone | Each version is a whole object and is charged as one ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)) |
| Protection from the first object on | The bucket can never return to the unversioned state, only to suspended ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)) |
| Nothing for a client to do | AWS recommends to wait 15 minutes after the first enabling before writing or deleting an object ([Enabling versioning on buckets](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)) |

**Recommended next step:** Before the bucket holds data that changes, add a lifecycle rule for old versions (decision 11). `NoncurrentVersionExpiration` removes them for good ([Deleting object versions from a versioning-enabled bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjectVersions.html)).

---

## 2. All Four Public Access Settings On

**Decision:** `main.tf` sets `block_public_acls`, `block_public_policy`, `ignore_public_acls` and `restrict_public_buckets` to `true` in `aws_s3_bucket_public_access_block.platform_baseline_bucket`.

**Rationale:**
- The bucket serves nobody outside the account. AWS advises to make sure a bucket is not public unless the internet has to read or write it ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)).
- A new bucket allows no public access by default, but users can change policies or permissions so that it does ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). The four settings guard against that later change.
- Each argument of the Terraform resource defaults to `false` when it is left out ([aws_s3_bucket_public_access_block](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket_public_access_block)). So all four are written out, and none rests on a default.
- In deployment-01 all four read back as true (evidence section 2, block I2).

**Comparison: the four settings:**

| Setting | In `main.tf` | What it does when it is on | Source |
|---|---|---|---|
| `block_public_acls` | true | Calls that set a public ACL on the bucket or an object fail | [Blocking public access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html) |
| `ignore_public_acls` | true | Public ACLs on the bucket and its objects are ignored | [Blocking public access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html) |
| `block_public_policy` | true | A bucket policy that allows public access is rejected | [Blocking public access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html) |
| `restrict_public_buckets` | true | A bucket with a public policy is open only to AWS service principals and authorized users of the owner's account | [Blocking public access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A public policy written by mistake is refused when it is attached | This bucket cannot serve a public website or a public download |
| The intent is four lines a reviewer can read | The settings hold for this bucket only; the account's own settings are not in this code |

**Production mitigations:**
1. Turn on all four settings for the account as well, which AWS recommends ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). Amazon S3 applies the most restrictive combination of the bucket's and the account's settings.
2. Watch for a change of the settings, for example with AWS Config (decision 11).

---

## 3. No Encryption Setting in the Code

**Decision:** `main.tf` declares no `aws_s3_bucket_server_side_encryption_configuration`. The bucket keeps the default encryption Amazon S3 gives every bucket.

**Rationale:**
- Amazon S3 applies server-side encryption with its own managed keys (SSE-S3) as the base level for every bucket, and encrypts all new objects with no extra charge and no effect on performance ([Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html)). A block that asks for SSE-S3 would repeat what is already there.
- New general purpose buckets also have uploads with customer-provided keys (SSE-C) blocked from the start ([Blocking or unblocking SSE-C for a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/blocking-unblocking-s3-c-encryption-gpb.html)).
- A default that nobody checks is an assumption, so the deployment checked it. The bucket read back `AES256` as its default and `SSE-C` as a blocked type (evidence section 2, block I4), and both uploads answered `AES256` (evidence section 3, blocks B1 and B2).

**Comparison: the encryption choices for new objects:**

| Choice | What it adds | What it costs | Source |
|---|---|---|---|
| SSE-S3, the default | Encryption at rest with keys Amazon S3 manages | No additional charge | [Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html) |
| SSE-KMS as the bucket's default | Control over key rotation and access policy grants | AWS KMS charges and request quotas; an S3 Bucket Key lowers the traffic to AWS KMS | [Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html) |
| SSE-C per request | The client brings the key with each request | Cannot be a bucket's default, and is blocked on a new bucket | [Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html), [Blocking or unblocking SSE-C](https://docs.aws.amazon.com/AmazonS3/latest/userguide/blocking-unblocking-s3-c-encryption-gpb.html) |
| In this project | SSE-S3, by default | No line of code | `main.tf` |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One resource less, and no line that only repeats a default | A reader of the code does not see that objects are encrypted; this decision and check I4 say so |
| Follows the service when AWS changes the default | The provider looks for drift of the encryption only where a value is configured ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)), so a change made by hand goes unseen |

**When to change:** When the data needs a key of your own, with its own rotation and access rules. Then declare SSE-KMS with a customer managed key and an S3 Bucket Key.

---

## 4. No Bucket Policy

**Decision:** `main.tf` declares no `aws_s3_bucket_policy`. Access to the bucket is left to the IAM permissions of the account.

**Rationale:**
- A new bucket and its objects allow no public access by default ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)), so no policy is needed to keep strangers out.
- A baseline has no known consumer: no other account, service or network to name in a statement. A policy written without one would be guesswork.
- In deployment-01 the read of the policy was refused with `NoSuchBucketPolicy` (evidence section 2, block I6), and a read of an existing object with no credentials was refused with status 403 and `AccessDenied` (evidence section 3, block B4). That check shows the refusal. It does not show which setting caused it: the bucket has no policy that would allow the read, and its public access block is on.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No permission beyond what IAM grants in the account | Nothing in the bucket itself refuses a request over plain HTTP |
| Nothing to review or to get wrong | Every rule about who may use the bucket is outside this code |

**Recommended next step:** Add a policy that denies requests without TLS, with the condition key `aws:SecureTransport`, as AWS recommends ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)). It is a denial and grants nothing, so the four settings of decision 2 can stay on.

---

## 5. The Bucket Name as a Variable with a Default

**Decision:** `variables.tf` declares `bucket_name` with the default `plat-tier2-s3-bucket-baseline-01`, and `main.tf` uses the variable for the bucket's name and for its `Name` tag.

**Rationale:**
- A general purpose bucket name must be unique across all AWS accounts in all Regions of a partition ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)). A name fixed in `main.tf` would force every reader to edit the code.
- The default carries the project's name, so the bucket is recognized in a list of buckets, and the deployment ran with no option for it (evidence section 1, block APPLY).
- The name holds nothing sensitive. AWS advises against sensitive information in a bucket name, because the name is visible in the URLs of the objects ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)).
- One variable sets the name and the `Name` tag, so the two cannot differ.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The code runs as it is, and another name is one option away | The default works for one bucket at a time in the whole partition, so a reader has to give a name |
| No edit of the code to change the name | After a destroy the name is free, and another account can take it ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)) |

**When to change:** When several environments use this code. Then build the name from a prefix and the environment, or remove the default so that Terraform asks for the name.

---

## 6. Each Setting as a Resource of Its Own

**Decision:** `main.tf` declares versioning and the public access block as two separate resources, and not as arguments inside `aws_s3_bucket`.

**Rationale:**
- The `versioning` argument inside `aws_s3_bucket` is deprecated and will be removed in a future major version of the provider, which names `aws_s3_bucket_versioning` as its replacement ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)). The code starts on the form that stays.
- A plan shows each setting under its own address, so a change of versioning is not hidden in a change of the bucket.
- In deployment-01 the state listed the three addresses (evidence section 1, block APPLY).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No deprecated argument in the code | Three blocks in place of one |
| A setting can be added or removed without touching the bucket's block | Removing the versioning resource suspends versioning on the bucket and does not remove it ([aws_s3_bucket_versioning](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket_versioning)) |

**When to change:** When several buckets need the same settings. Then put the three resources into a module, with the name as its input.

---

## 7. No `force_destroy`

**Decision:** The bucket in `main.tf` does not set `force_destroy`, so a destroy never empties the bucket.

**Rationale:**
- With `force_destroy` set, all objects are deleted when the bucket is destroyed, and they cannot be recovered ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)). That would undo the protection decision 1 gives.
- A bucket can be deleted only when it is empty, and with versioning all object versions must be gone first ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). The error that stops the destroy is wanted here.
- In deployment-01 the bucket was listed first, the two versions of the test object were deleted by their version IDs, and the bucket was listed again and found empty. Then the destroy ran (evidence section 4, block DESTROY).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| `terraform destroy` cannot delete data by itself | The bucket has to be emptied first, versions and delete markers included |
| Whoever empties the bucket sees what is in it | One more step in a pipeline that tears environments down |

**When to change:** For short-lived test environments whose content has no value. Set it there only, through a variable that defaults to `false`.

---

## 8. Tags Through the Provider's Default Tags

**Decision:** `Project`, `Tier` and `ManagedBy` are set once, in `default_tags` in `provider.tf`. The bucket sets only its own `Name` in `main.tf`.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. A tag set on a resource overwrites a default tag with the same key ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)).
- The value of `Project` is the variable `project_name` in `variables.tf`, so the bucket is found by one tag. The cleanup of deployment-01 searched the account's buckets by it (evidence section 4, block CLEANUP).
- In deployment-01 the bucket carried exactly these four tags (evidence section 2, block I5).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One place to change a common tag | A reader must look in `provider.tf` to see all the tags of the bucket |
| The cleanup can search by the `Project` tag | The versioning and the public access block have no tags in `main.tf` and are not found that way |

**When to change:** When different resources need different owners or cost centers. Then add those tags per resource.

---

## 9. Local State, No Backend

**Decision:** The `terraform` block in `versions.tf` declares no backend, and no other file does. State is the file `terraform.tfstate` in this folder and is never committed.

**Rationale:**
- One person applies and destroys this project in one sitting.
- A remote backend needs resources of its own, which would have to exist before this project and outlive it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs on the local file system ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| No extra resources to clean up | Local state is a plaintext file and is to be treated as sensitive ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). It must be kept out of git and backed up somewhere private |

**Production mitigations:**
1. A remote backend with locking and encryption at rest. The S3 backend locks with `use_lockfile`, and HashiCorp points to Bucket Versioning for its bucket ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)), which is what this project demonstrates.
2. State access limited to the people and pipelines that run Terraform.

---

## 10. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file `.terraform.lock.hcl` is committed and holds the exact provider version, 5.100.0.

**Rationale:**
- The dependency lock file records the versions Terraform selected, so that it makes the same decisions again, and HashiCorp says to include it in version control ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)).
- `~>` lets only the last named part of a version increase ([Version constraints](https://developer.hashicorp.com/terraform/language/expressions/version-constraints)), so `~> 5.0` stays within major version 5, and an upgrade beyond it is a decision and not an accident.
- Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | Moving to a newer provider is a deliberate step: `terraform init -upgrade`, then a review of the plan |
| A clear floor for the Terraform version | The AWS provider is held to major version 5 |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.

---

## 11. What This Baseline Leaves Out

**Decision:** `main.tf` declares no lifecycle rule, no access logging, no replication, no Object Lock and no object. The encryption and the bucket policy it leaves out are decisions 3 and 4.

**Rationale:**
- The project is one bucket that is private and recoverable. Each item left out needs something this baseline does not have: a retention rule, a second bucket, a second Region or a legal requirement.
- Versioning is the ground two of them stand on: replication across Regions requires it on both buckets ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)), and a lifecycle rule for old versions has work only where versions are kept.
- The content is not part of the infrastructure. In deployment-01 one small test object was written by the checks and removed before the destroy (evidence section 3, blocks B1 to B3; evidence section 4, block DESTROY).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Three resources that can be read in one sitting | Old versions stay, and are charged, until somebody deletes them |
| Nothing that costs money while the bucket is empty | No record of who read or changed an object |

**Recommended next step:** Before the bucket holds real data, in this order: a lifecycle rule for noncurrent versions, the policy of decision 4 that refuses plain HTTP, and server access logging or AWS CloudTrail data events, which AWS names for request records ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)).
