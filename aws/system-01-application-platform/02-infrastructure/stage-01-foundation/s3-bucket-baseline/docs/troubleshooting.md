# Troubleshooting: S3 Bucket Baseline

Sections 1 to 7 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### Terraform is older than `versions.tf` allows

**Source:** [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform)

**Symptom:** Terraform prints an error about the required version and exits without taking any action. The page gives no fixed message, so none is shown.

**Cause:** the installed Terraform does not meet `required_version = ">= 1.5.0"` in `versions.tf`.

**Fix:**
```bash
terraform version
```
Install Terraform 1.5.0 or later, then run `terraform init -lockfile=readonly` again.

---

### Provider does not match the lock file

**Source:** [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init), [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)

**Symptom:** `terraform init -lockfile=readonly` stops with an error. The official pages give no fixed message for this case, so none is shown.

**Cause:** with `-lockfile=readonly`, Terraform does not change `.terraform.lock.hcl` and checks what it installs against the checksums recorded there. If none of them matches, it returns an error.

**Fix:**
1. Find out why it differs before changing anything:
   ```bash
   git status --short .terraform.lock.hcl versions.tf
   git diff -- .terraform.lock.hcl versions.tf
   ```
2. Only if a provider upgrade is intended, upgrade as a change of its own and review the new lock file:
   ```bash
   terraform init -upgrade
   git diff -- .terraform.lock.hcl
   ```

---

## 2. AWS Permission Errors

### `AccessDenied` on an Amazon S3 action of the deployment

**Source:** [Troubleshoot access denied (403 Forbidden) errors in Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/troubleshoot-403-errors.html), [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)

**Symptom:**

```
AccessDenied
```

The status is 403. The full message can carry the caller's ARN, so it is not reproduced here.

**Cause:** AWS denied the request explicitly or implicitly. An implicit denial means that no statement allows the action for the identity that runs Terraform; an explicit denial means that a policy holds a Deny statement for it.

**Fix:**
1. See who the caller is, without printing the account ID:
   ```bash
   aws sts get-caller-identity --query 'Arn' --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/'
   ```
2. Find the call that fails by reading one setting at a time, read-only:
   ```bash
   aws s3api get-bucket-versioning --bucket <your-bucket-name> --query Status --output text
   aws s3api get-public-access-block --bucket <your-bucket-name> --query PublicAccessBlockConfiguration --output json
   aws s3api get-bucket-encryption --bucket <your-bucket-name> --query ServerSideEncryptionConfiguration.Rules --output json
   ```
3. For an implicit denial, allow the missing action for that one bucket. For an explicit denial, find the Deny statement first.

---

### `ExpiredToken` or `InvalidAccessKeyId`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)

**Symptom:**

```
ExpiredToken
```

**Cause:** the token the request was signed with has expired (status 400), or, for `InvalidAccessKeyId` (status 403), the access key ID does not exist in the records of AWS. The profile in use holds credentials that are out of date.

**Fix:** sign in again for the profile, then check the account before anything else:
```bash
aws sts get-caller-identity --query Account --output text
```

---

## 3. Bucket Creation

### `BucketAlreadyExists`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)

**Symptom:**

```
BucketAlreadyExists
```

**Cause:** the requested name is not available, status 409. A name must be unique across all AWS accounts of the partition, so it can be taken by an account you cannot see. The default of `bucket_name` in `variables.tf` is one name for all readers of this code (`docs/design-decisions.md`, decision 5).

**Fix:** plan again under a name of your own:
```bash
terraform plan -var="bucket_name=<another-name>" -out=s3-bucket-baseline-deployment-01.tfplan
```

---

### `BucketAlreadyOwnedByYou`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:**

```
BucketAlreadyOwnedByYou
```

**Cause:** the bucket already exists and this account owns it, status 409, for example from an earlier apply whose state was lost. The page lists this error for all Regions except US East (N. Virginia), the default Region of this module. There Amazon S3 answers a repeated create with 200 and resets the bucket's ACLs, so this error does not appear. A `BucketAlreadyExists` there does not prove that the bucket belongs to somebody else: list your own buckets first.

**Fix:**
1. See whether the bucket is yours and what it holds:
   ```bash
   aws s3api list-buckets --query "Buckets[?Name=='<your-bucket-name>'].Name" --output json
   aws s3api list-object-versions --bucket <your-bucket-name> --query 'Versions[].[Key,VersionId]' --output json
   ```
2. If it belongs to this project, bring it into the state rather than creating it again:
   ```hcl
   import {
     to = aws_s3_bucket.platform_baseline_bucket
     id = "<your-bucket-name>"
   }
   ```

---

### `InvalidBucketName`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)

**Symptom:**

```
InvalidBucketName
```

**Cause:** the name is not valid, status 400. A name is 3 to 63 characters long, holds only lowercase letters, numbers, periods and hyphens, and begins and ends with a letter or a number. Some prefixes and suffixes are reserved.

**Fix:** choose a name inside the rules and plan again:
```bash
terraform plan -var="bucket_name=<a-valid-name>" -out=s3-bucket-baseline-deployment-01.tfplan
```

---

## 4. Versioning

### `NoSuchKey` for an object that was just uploaded

**Source:** [Enabling versioning on buckets](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)

**Symptom:**

```
NoSuchKey
```

**Cause:** versioning was enabled on the bucket for the first time a short while ago. It can take up to 15 minutes until the change has reached all of Amazon S3, and in that time a read of an object created or updated after the enabling may answer 404 `NoSuchKey`. AWS recommends to write and delete nothing for 15 minutes.

**Fix:** wait until 15 minutes have passed since the apply, then read the object again:
```bash
aws s3api get-object --bucket <your-bucket-name> --key <key> --query ContentLength --output text /tmp/plat-read-back.txt
```

---

### An object has disappeared after a delete

**Source:** [Deleting Amazon S3 objects](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjects.html), [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)

**Symptom:** a read of the object answers `NoSuchKey`, status 404, although nobody removed its versions.

**Cause:** a delete that names no version creates a delete marker over the current version, and the object disappears from the bucket. Its versions are still there. Check B3 of deployment-01 brought this about on purpose and undid it (evidence section 3, block B3).

**Fix:**
1. Find the delete marker of the key:
   ```bash
   aws s3api list-object-versions --bucket <your-bucket-name> --prefix <key> --query 'DeleteMarkers[?IsLatest].[Key,VersionId]' --output json
   ```
2. Delete the marker by its version ID. The object then reappears:
   ```bash
   aws s3api delete-object --bucket <your-bucket-name> --key <key> --version-id <marker-version-id> --query '[DeleteMarker,VersionId]' --output json
   ```

---

### Storage grows although objects are overwritten or deleted

**Source:** [Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html), [Deleting object versions from a versioning-enabled bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjectVersions.html)

**Symptom:** the bill for the bucket rises while the number of objects a plain listing shows stays the same. There is no error message.

**Cause:** every version is kept and charged as a whole object. This project has no lifecycle rule that removes old versions (`docs/design-decisions.md`, decision 11).

**Fix:**
1. Count what is stored:
   ```bash
   aws s3api list-object-versions --bucket <your-bucket-name> --query '{Versions:length(Versions||`[]`),DeleteMarkers:length(DeleteMarkers||`[]`)}' --output json
   ```
2. Add a rule that removes noncurrent versions after a time you choose. Versions it removes cannot be recovered:
   ```hcl
   resource "aws_s3_bucket_lifecycle_configuration" "platform_baseline_bucket" {
     bucket     = aws_s3_bucket.platform_baseline_bucket.id
     depends_on = [aws_s3_bucket_versioning.platform_baseline_bucket]

     rule {
       id     = "expire-noncurrent-versions"
       status = "Enabled"

       filter {}

       noncurrent_version_expiration {
         noncurrent_days = 30
       }
     }
   }
   ```

---

## 5. Public Access, ACLs and Encryption

### A bucket policy that allows public access is rejected

**Source:** [Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)

**Symptom:** attaching a policy with a statement for everyone is refused. The page gives no fixed message, so none is shown.

**Cause:** `block_public_policy` is `true` in `main.tf`. With it, Amazon S3 rejects a bucket policy that allows public access. Amazon S3 treats a policy as public until it finds that access goes only to fixed values, such as a named principal.

**Fix:** name the principal that needs access in the statement. Confirm that the setting is still on, and leave it on:
```bash
aws s3api get-public-access-block --bucket <your-bucket-name> --query PublicAccessBlockConfiguration.BlockPublicPolicy --output json
```

---

### `AccessControlListNotSupported`

**Source:** [Object Ownership: Troubleshooting](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-ownership-error-responses.html), [Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)

**Symptom:**

```
AccessControlListNotSupported
```

**Cause:** a request sets an ACL, for example `--acl public-read` on an upload, and gets status 400. ACLs are disabled for new buckets by default, and the code of this project does not turn them on.

**Fix:** leave the ACL out of the request and grant access by policy:
```bash
aws s3api put-object --bucket <your-bucket-name> --key <key> --body <file> --query VersionId --output text
```

---

### `AccessDenied` on an upload with a customer-provided key

**Source:** [Blocking or unblocking SSE-C for a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/blocking-unblocking-s3-c-encryption-gpb.html)

**Symptom:**

```
AccessDenied
```

**Cause:** the upload asks for SSE-C. New general purpose buckets have SSE-C disabled by default, and such an upload is rejected with status 403. The code of this project does not change that (`docs/design-decisions.md`, decision 3).

**Fix:** upload without the SSE-C headers; the object is encrypted by the bucket's default. See which types are blocked:
```bash
aws s3api get-bucket-encryption --bucket <your-bucket-name> --query 'ServerSideEncryptionConfiguration.Rules[0].BlockedEncryptionTypes.EncryptionType' --output json
```

---

## 6. Destroy and Cleanup

### `BucketNotEmpty`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [Emptying a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/empty-bucket.html)

**Symptom:**

```
BucketNotEmpty
```

**Cause:** the bucket that was to be deleted is not empty, status 409. All object versions and all delete markers must be deleted before the bucket can be. A plain listing can show an empty bucket that still holds both. `main.tf` sets no `force_destroy`, so Terraform does not empty the bucket (`docs/design-decisions.md`, decision 7).

**Fix:**
1. See every version and every delete marker:
   ```bash
   aws s3api list-object-versions --bucket <your-bucket-name> --query '{Versions:Versions[].[Key,VersionId],DeleteMarkers:DeleteMarkers[].[Key,VersionId]}' --output json
   ```
2. Delete those you put there, each by its version ID, then destroy again. A version deleted this way cannot be recovered:
   ```bash
   aws s3api delete-object --bucket <your-bucket-name> --key <key> --version-id <version-id> --query VersionId --output text
   terraform destroy -var="bucket_name=<your-bucket-name>"
   ```

---

### The bucket name is taken after a destroy

**Source:** [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html), [Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)

**Symptom:** a new apply under the old name fails with `BucketAlreadyExists`. There is no message of its own.

**Cause:** after a bucket is deleted, another AWS account can create a bucket of that name. The naming rules also say that a name might not become available again at once, and in some cases not at all.

**Fix:** plan under a new name:
```bash
terraform plan -var="bucket_name=<another-name>" -out=s3-bucket-baseline-deployment-01.tfplan
```
Where the name must be kept, the page recommends emptying the bucket and keeping it.

---

## 7. Terraform State and Plan

### The state is locked

**Source:** [State: Locking](https://developer.hashicorp.com/terraform/language/state/locking)

**Symptom:** Terraform cannot acquire the lock on the state and does not continue. The page gives no fixed message, so none is shown.

**Cause:** another Terraform command holds the lock on the state, or one stopped without releasing it.

**Fix:** confirm that no other Terraform command is running in this folder, then release the lock by its ID, which the command requires. HashiCorp warns to unlock only your own lock:
```bash
terraform force-unlock <lock-id>
```

---

### A saved plan is applied with `-var`

**Source:** [terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)

**Symptom:** `terraform apply` is given a saved plan file together with a `-var` option, which Terraform does not accept. The page gives no fixed message, so none is shown.

**Cause:** with a saved plan no further planning options can be given. The plan file already holds the final result of those options, the bucket name included.

**Fix:** give the name when the plan is made, and apply the file alone:
```bash
terraform plan -var="bucket_name=<your-bucket-name>" -out=s3-bucket-baseline-deployment-01.tfplan
terraform apply s3-bucket-baseline-deployment-01.tfplan
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/s3-bucket-baseline-deployment-01.txt`, sections 1 to 4). The three issues below were found on review of the code and the documents before the deployment. They are taken from the private record of the build. The console view of the finished bucket is in step 7 of `docs/setup-guide.md`, Via AWS Console.

### The documents named resources the code did not create

**Symptom:** on review before the deployment, `README.md` and `docs/architecture.md` listed four resources: the bucket, its versioning, its encryption configuration and its public access block. `main.tf` declared the bucket alone.

**Cause:** why the code and the documents differed is not on record.

**Fix:** versioning and the public access block were added to `main.tf` (`docs/design-decisions.md`, decisions 1, 2 and 6). The encryption configuration was not added, because it would repeat the service's default; that choice is decision 3. The documents were written again from the code. The deployment created the three resources (evidence section 1, block APPLY).

```bash
terraform state list
```

---

### The tags did not follow the repository's convention

**Symptom:** on review against the repository's reference project, `provider.tf` declared no `default_tags`. The bucket set `Name`, `Environment` and `Project` itself, and the `Project` tag held `tier1-devops-platform`, which does not name this project.

**Cause:** why the tags were written so is not on record.

**Fix:** `default_tags` with `Project`, `Tier` and `ManagedBy` was added to `provider.tf` and the variable `project_name` to `variables.tf`; the `Environment` tag was removed, and the bucket keeps only its `Name` in `main.tf` (`docs/design-decisions.md`, decision 8). The deployment showed exactly the four tags on the bucket (evidence section 2, block I5).

```bash
aws s3api get-bucket-tagging --bucket <your-bucket-name> --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
```

---

### The bucket name was fixed in the code

**Symptom:** on review before the deployment, `main.tf` held the bucket name as a literal, `tier1-platform-baseline-demo-bucket`. A reader could change it only by editing the resource, and it carried another tier than this project's.

**Cause:** why the name was written so is not on record.

**Fix:** the name became the variable `bucket_name` in `variables.tf`, with a default that carries the project's name (`docs/design-decisions.md`, decision 5). The deployment's output shows that name (evidence section 1, block OUTPUTS).

```bash
terraform output s3_bucket_name
```
