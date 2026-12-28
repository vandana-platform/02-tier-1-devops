# Troubleshooting: S3 Static Site

Sections 1 to 7 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### `Unsupported Terraform Core version`

**Source:** [Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions), [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform)

**Symptom:**

```
Error: Unsupported Terraform Core version
```

**Cause:** the installed Terraform is older than `required_version = ">= 1.5.0"` in `versions.tf`. Terraform prints an error and exits without taking any action.

**Fix:**
```bash
terraform version
```
Install Terraform 1.5.0 or later, then run `terraform init -lockfile=readonly` again.

---

### Provider does not match the lock file

**Source:** [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init), [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)

**Symptom:** `terraform init -lockfile=readonly` stops with an error and installs nothing new. The official pages give no fixed message for this case, so none is shown.

**Cause:** with `-lockfile=readonly`, Terraform does not change `.terraform.lock.hcl` and checks what it installs against the checksums recorded there. A provider that differs from the record is refused.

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

**Cause:** AWS denied the request explicitly or implicitly. An implicit denial means no statement allows the action for the identity that runs Terraform; an explicit denial means a policy holds a Deny statement for it.

**Fix:**
1. See who the caller is, without printing the account ID:
   ```bash
   aws sts get-caller-identity --query 'Arn' --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/'
   ```
2. Find the call that fails by reading one setting at a time, read-only:
   ```bash
   aws s3api get-bucket-website --bucket <your-bucket-name> --query '{Index:IndexDocument.Suffix,Error:ErrorDocument.Key}' --output json
   aws s3api get-public-access-block --bucket <your-bucket-name> --query PublicAccessBlockConfiguration --output json
   aws s3api get-bucket-policy-status --bucket <your-bucket-name> --query PolicyStatus.IsPublic --output json
   ```
3. For an implicit denial, allow the missing action for that one bucket. For an explicit denial, find the Deny statement first.

---

### `ExpiredToken` or `InvalidAccessKeyId`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)

**Symptom:**

```
ExpiredToken
```

**Cause:** the token the request was signed with has expired (status 400), or, for `InvalidAccessKeyId` (status 403), the access key ID is not in the records of AWS. The profile in use holds credentials that are out of date.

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

**Cause:** the requested name is not available, status 409. The namespace of general purpose buckets is shared by all AWS accounts, so the name can be taken by an account you cannot see. `variables.tf` gives `bucket_name` no default for this reason (`docs/design-decisions.md`, decision 8).

**Fix:**
1. Ask Amazon S3 about the name. The call answers 200 when the bucket exists and you have permission to access it, and otherwise a generic 400, 403 or 404 with no message body ([HeadBucket](https://docs.aws.amazon.com/AmazonS3/latest/API/API_HeadBucket.html)):
   ```bash
   aws s3api head-bucket --bucket <your-bucket-name>
   ```
2. Plan again under another name:
   ```bash
   terraform plan -var="bucket_name=<another-name>" -out=s3-static-site-deployment-01.tfplan
   ```

---

### `BucketAlreadyOwnedByYou`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)

**Symptom:**

```
BucketAlreadyOwnedByYou
```

**Cause:** the bucket already exists and this account owns it, status 409, for example from an earlier apply whose state was lost. The page lists this error for all Regions except US East (N. Virginia), which is the default Region of this module.

**Fix:**
1. See whether the bucket is yours and what it holds:
   ```bash
   aws s3api list-buckets --query "Buckets[?Name=='<your-bucket-name>'].Name" --output json
   aws s3api list-objects-v2 --bucket <your-bucket-name> --query 'Contents[].Key' --output json
   ```
2. If it belongs to this project, bring it into the state rather than creating it again ([import block reference](https://developer.hashicorp.com/terraform/language/block/import)):
   ```hcl
   import {
     to = aws_s3_bucket.static_site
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

**Cause:** the name is not valid, status 400. A name is 3 to 63 characters long, holds only lowercase letters, numbers, periods and hyphens, and begins and ends with a letter or a number.

**Fix:** choose a name inside the rules and plan again:
```bash
terraform plan -var="bucket_name=<a-valid-name>" -out=s3-static-site-deployment-01.tfplan
```

---

## 4. Public Access and the Bucket Policy

### The bucket policy is rejected at the apply

**Source:** [Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html), [PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html)

**Symptom:** the apply creates the bucket and stops at `aws_s3_bucket_policy.static_site`. The page says the call that puts a public policy is rejected and gives no fixed message, so none is shown.

**Cause:** `BlockPublicPolicy` is on, for the bucket or for the account, and Amazon S3 then rejects a bucket policy that allows public access. Amazon S3 applies the most restrictive combination of the settings of the bucket and of the account. `main.tf` sets the bucket's setting to false (`docs/design-decisions.md`, decision 3) and declares `depends_on` so that the policy comes after it (decision 6); the account's setting is outside this code.

**Fix:**
1. Read the bucket's settings, then the account's. The second command needs your account ID; take it into a shell variable so that it is not printed:
   ```bash
   aws s3api get-public-access-block --bucket <your-bucket-name> --query PublicAccessBlockConfiguration --output json
   ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
   aws s3control get-public-access-block --account-id "$ACCOUNT" --query PublicAccessBlockConfiguration --output json
   ```
2. If the account's setting is on, that is a decision of the account's owner. Do not turn it off for a lab without that decision. The other way to serve the site is a private bucket behind CloudFront (`docs/design-decisions.md`, decision 2, mitigation 1).

---

### The policy is attached, and visitors still get 403

**Source:** [Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html), [Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html)

**Symptom:** the website endpoint answers a request for an object that exists with this status. The page describes it for an object that is not publicly readable.

```
403 Forbidden
```

**Cause:** `RestrictPublicBuckets` is on, for the bucket or for the account. Amazon S3 then limits access to a bucket with a public policy to AWS service principals and authorized users of the owner's account, so the policy is stored and lets no anonymous visitor in (`docs/design-decisions.md`, decision 4). A policy statement that no longer covers the object gives the same status.

**Fix:**
1. Read what Amazon S3 itself says about the bucket:
   ```bash
   aws s3api get-bucket-policy-status --bucket <your-bucket-name> --query PolicyStatus.IsPublic --output json
   aws s3api get-public-access-block --bucket <your-bucket-name> --query PublicAccessBlockConfiguration --output json
   aws s3api get-bucket-policy --bucket <your-bucket-name> --query Policy --output text
   ```
2. Compare the three answers with the checks I2, I3 and I4 in step 8 of `docs/setup-guide.md`. To see the same settings on screen, follow step 8 of `docs/setup-guide.md`, Via AWS Console.

---

### A public ACL on an object has no effect

**Source:** [Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)

**Symptom:** an upload that carries a public ACL fails, or a public ACL set earlier opens nothing. The page gives no fixed message for this case, so none is shown.

**Cause:** this is what the code asks for. With `BlockPublicAcls` on, a request that includes a public ACL fails, and with `IgnorePublicAcls` on, Amazon S3 ignores public ACLs on the bucket and its objects. `main.tf` keeps both on, so that the bucket policy is the only way in for the public (`docs/design-decisions.md`, decision 5).

**Fix:** upload without an ACL. The policy already makes every object readable:
```bash
aws s3api put-object --bucket <your-bucket-name> --key index.html --body index.html --content-type text/html --query ServerSideEncryption --output text
```

---

## 5. Website Endpoint

### 404 Not Found at the website endpoint

**Source:** [Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html), [Configuring an index document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/IndexDocumentSupport.html)

**Symptom:** the website endpoint answers with this status. With an error document configured and uploaded, the body is that document; some browsers show a page of their own for a 404 instead.

```
404 Not Found
```

**Cause:** the page lists four causes: the key does not exist; Amazon S3 infers that an index document was requested and it does not exist; the bucket in the address does not exist; or the bucket exists and is not configured as a website. Right after the apply of this module the second cause applies to the root of the site, because the code uploads no object (`docs/design-decisions.md`, decision 12). The index document name is case sensitive.

**Fix:**
1. See what the bucket holds and what the website configuration names:
   ```bash
   aws s3api list-objects-v2 --bucket <your-bucket-name> --query 'Contents[].[Key,Size]' --output json
   aws s3api get-bucket-website --bucket <your-bucket-name> --query '{Index:IndexDocument.Suffix,Error:ErrorDocument.Key}' --output json
   ```
2. Upload the missing document under exactly the configured name, as step 7 of `docs/setup-guide.md` does.

---

### The site cannot be opened over HTTPS

**Source:** [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)

**Symptom:** a request for `https://` and the website endpoint gets no page. The page states that website endpoints do not support HTTPS and gives no message for the attempt, so none is shown.

**Cause:** an Amazon S3 website endpoint serves HTTP only. This module creates nothing in front of the bucket (`docs/design-decisions.md`, decision 12).

**Fix:** use `http://` for the website endpoint. Print it with its scheme:
```bash
echo "http://$(terraform output -raw website_endpoint)"
```
For HTTPS, put Amazon CloudFront in front of the bucket, which the same page names as the way to serve such a site over HTTPS.

---

### A write or a listing sent to the website endpoint fails

**Source:** [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)

**Symptom:** a PUT, a DELETE or a request for a listing sent to the website endpoint is not carried out. The page gives no fixed message for this case, so none is shown.

**Cause:** the website endpoint supports only GET and HEAD requests on objects, and a GET of its root returns the index document, not a list of keys. All other operations belong to the REST API endpoint of the bucket and need credentials.

**Fix:** use the AWS CLI, which calls the REST API with your credentials:
```bash
aws s3api list-objects-v2 --bucket <your-bucket-name> --query 'Contents[].Key' --output json
```

---

### 400 at the website endpoint of another Region

**Source:** [Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html)

**Symptom:** the website endpoint answers with this status.

```
400 Malformed Request
```

**Cause:** the bucket was addressed through the website endpoint of a Region it is not in. The endpoint carries the Region, and the bucket is in the Region of `aws_region` in `variables.tf`.

**Fix:** take the address from the output, never by hand:
```bash
terraform output -raw website_endpoint
```

---

## 6. Destroy and Cleanup

### `BucketNotEmpty`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)

**Symptom:**

```
BucketNotEmpty
```

**Cause:** the bucket that was to be deleted is not empty, status 409. A bucket can be deleted only when it holds no object, and with versioning all object versions must be gone as well. `main.tf` sets no `force_destroy`, so Terraform does not empty the bucket (`docs/design-decisions.md`, decision 12).

**Fix:**
1. See what is in the bucket, current objects and versions:
   ```bash
   aws s3api list-objects-v2 --bucket <your-bucket-name> --query 'Contents[].Key' --output json
   aws s3api list-object-versions --bucket <your-bucket-name> --query '{Versions:length(Versions||`[]`),DeleteMarkers:length(DeleteMarkers||`[]`)}' --output json
   ```
2. Delete the keys you put there, one by one, then destroy again:
   ```bash
   aws s3api delete-object --bucket <your-bucket-name> --key <key> --query DeleteMarker --output text
   terraform destroy -var="bucket_name=<your-bucket-name>"
   ```

---

### The bucket name is taken after a destroy

**Source:** [Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)

**Symptom:** a new apply under the old name fails with `BucketAlreadyExists`, or the old address answers with content that is not yours. There is no message of its own.

**Cause:** after a bucket is deleted its name is free, and another AWS account can create a bucket of that name and receive the requests meant for the deleted one. The page also says that a deletion takes time to propagate.

**Fix:** check the name before you plan, and plan under a new name if it is gone:
```bash
aws s3api head-bucket --bucket <your-bucket-name>
```
Where the name must be kept, the page recommends emptying the bucket and keeping it.

---

## 7. Terraform State and Variables

### Terraform asks for `bucket_name`, or stops without it

**Source:** [Use input variables to add module arguments](https://developer.hashicorp.com/terraform/language/values/variables), [terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)

**Symptom:** `terraform plan` or `terraform destroy` waits for a value at a prompt. With `-input=false` there is no prompt. The pages give no fixed message for that case, so none is shown.

**Cause:** `bucket_name` has no default in `variables.tf` (`docs/design-decisions.md`, decision 8). When a variable has no default and no value is given, Terraform prompts for one before it generates a plan, and `-input=false` turns the prompt off.

**Fix:** give the name on the command line:
```bash
terraform plan -var="bucket_name=<your-bucket-name>" -out=s3-static-site-deployment-01.tfplan
```

---

### `Error acquiring the state lock`

**Source:** [State: Locking](https://developer.hashicorp.com/terraform/language/state/locking), [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)

**Symptom:**

```
Error: Error acquiring the state lock
```

**Cause:** another Terraform command holds the lock on the state, or one stopped without releasing it. If locking fails, Terraform does not continue.

**Fix:** confirm that no other Terraform command is running in this folder, then release the lock with the ID Terraform printed:
```bash
terraform force-unlock <lock-id>
```

---

### Saved plan no longer matches the state

**Source:** [Apply Terraform configuration](https://developer.hashicorp.com/terraform/tutorials/cli/apply)

**Symptom:** the apply of a saved plan is refused after the state changed. The exact output is in the linked tutorial and is not copied here.

**Cause:** a saved plan describes changes against the state it was made from. Any command that writes the state afterwards makes the plan out of date.

**Fix:** plan again, review, and apply the new file:
```bash
terraform plan -var="bucket_name=<your-bucket-name>" -out=s3-static-site-deployment-01.tfplan
terraform show -no-color s3-static-site-deployment-01.tfplan | grep -E '^  # |^Plan:'
terraform apply s3-static-site-deployment-01.tfplan
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the upload of the test pages, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/s3-static-site-deployment-01.txt`, sections 1 to 4). The first four issues below were found on review of the code before the deployment, and the fifth during the look at the console while the bucket existed. They are the changes of substance to the code; the new layout of the two blocks of the website configuration in `main.tf` is not listed. They are taken from the private record of the build.

### All four public access settings were off

**Symptom:** on review before the deployment, `aws_s3_bucket_public_access_block.static_site` set all four settings to false, the two for ACLs among them, although the site is opened by a bucket policy and uses no ACL.

**Cause:** why the code was written so is not on record. The AWS walkthrough for a website turns all four off ([Setting permissions for website access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteAccessPermissionsReqd.html)), and the code matched it. Two of the four concern access control lists only and are not needed for a policy.

**Fix:** `block_public_acls` and `ignore_public_acls` were set to true in `main.tf`, and each public permission that remains got a decision of its own (`docs/design-decisions.md`, decisions 2 to 5). The deployment read the four settings back and served the site with the two on (evidence section 2, block I3; evidence section 3, block B1).

```bash
aws s3api get-public-access-block --bucket <your-bucket-name> --query PublicAccessBlockConfiguration --output json
```

---

### The tags did not follow the repository's convention

**Symptom:** on review against the repository's reference project, `provider.tf` declared no `default_tags`. The bucket set `Name`, `Environment` and `ManagedBy` itself, and `variables.tf` held a variable `environment` that fed only that tag.

**Cause:** the code was written before the tagging convention existed.

**Fix:** `default_tags` with `Project`, `Tier` and `ManagedBy` was added to `provider.tf` and the variable `project_name` to `variables.tf`; the `Environment` tag and its variable were removed, and the bucket keeps only its `Name` in `main.tf`. The deployment showed exactly the four tags on the bucket (evidence section 2, block I5).

```bash
aws s3api get-bucket-tagging --bucket <your-bucket-name> --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
```

---

### The plan could not show the public statement

**Symptom:** on review before the deployment, the statement of the bucket policy in `main.tf` took its resource from the bucket resource's `arn` attribute, as `"${aws_s3_bucket.static_site.arn}/*"`.

**Cause:** that attribute is set when the bucket is created. A policy built from it is not known in a plan that is made before the bucket exists, and the plan is what is reviewed before the bucket is made public. No plan was made with the old line; it was changed on review.

**Fix:** the resource is written from the variable, as `"arn:aws:s3:::${var.bucket_name}/*"` (`docs/design-decisions.md`, decision 7). The policy read back after the apply carried the resource in this form (evidence section 2, block I2).

```bash
aws s3api get-bucket-policy --bucket <your-bucket-name> --query Policy --output text
```

---

### The Terraform version floor was below the repository's convention

**Symptom:** on review before the deployment, `versions.tf` required Terraform `>= 1.0`. The repository's convention is `>= 1.5.0`.

**Cause:** why the lower floor was written is not on record.

**Fix:** `required_version` was set to `>= 1.5.0` in `versions.tf` (`docs/design-decisions.md`, decision 11). Deployment-01 ran with Terraform 1.14.6 (evidence section 1, block VERSIONS).

```bash
terraform version
```

---

### The console did not say whether the bucket is public

**Symptom:** during the deployment the Permissions tab of the bucket was expected to name the bucket as public. Its overview showed an access finding section with a link to an analyzer and no such word, and the page carried no public label.

**Cause:** not established. The section's own text said that access findings are provided by IAM external access analyzers; why no finding was shown for this bucket was not looked into.

**Fix:** the public status was read from Amazon S3 itself by the CLI, which answered `true` (evidence section 2, block I4). The setup guide describes the console as it was seen and takes the proof from the CLI check.

```bash
aws s3api get-bucket-policy-status --bucket <your-bucket-name> --query PolicyStatus.IsPublic --output json
```
