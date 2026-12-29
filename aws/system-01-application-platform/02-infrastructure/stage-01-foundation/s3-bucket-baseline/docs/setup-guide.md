# Setup Guide: S3 Bucket Baseline

Step-by-step instructions to deploy, verify, and tear down the S3 Bucket Baseline using Terraform.

This module provisions an Amazon S3 bucket with versioning enabled and all four public access settings on. It demonstrates a private storage baseline in which an overwritten or deleted object can be brought back, as Infrastructure as Code as part of the Application Platform foundation.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/s3-bucket-baseline-deployment-01.txt` and followed by its source. The account ID would be masked as `<AWS_ACCOUNT_ID>`; no line of this deployment's output held one. The bucket name `plat-tier2-s3-bucket-baseline-01` and the version IDs of the test object are the deployment's own and are shown. In your account the bucket name is the one you choose, and every version ID differs. The deployment used the default name, so its commands carry no `-var`; this guide passes your name to each plan and to the destroy. The two test files that step 8 makes are shorter than the deployment's, so the lengths in your output differ from those shown. The deployment's scripts added `-input=false` and `-no-color` to the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The anonymous read of step 8 was sent by the deployment's script as a plain HTTP request, so its block holds a line that begins with the word request. The `grep` lines of step 5 and step 8, the `date` line of step 6, the `cmp` and `curl` lines of step 8, the loop of step 10 and the three commands that confirm the cleanup are this guide's way to the same reads; nobody ran them in deployment-01.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| A bucket name | Unique across all AWS accounts of the partition; see the [naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html) |
| Permissions | In Amazon S3, for one bucket: create, read, tag and delete the bucket; read and set its versioning and its public access block; read its encryption setting and its bucket policy; put, read, list and delete objects, their versions and their delete markers. For the cleanup check also listing the buckets of the account |
| `curl` | Any version, for the anonymous read of step 8 |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-01-application-platform/02-infrastructure/stage-01-foundation/s3-bucket-baseline
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active before proceeding, and set the bucket name once for the commands of this guide:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
export BUCKET=<your-bucket-name>
```

> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat. Use a named profile; do not export access keys into the shell.

---

## 3. Initialize Terraform

Downloads the AWS provider at the version the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 1, block VERSIONS.*
<!-- /evidence -->

---

## 4. Validate the Configuration

Checks formatting, syntax and internal consistency. The validation does not contact AWS ([terraform validate](https://developer.hashicorp.com/terraform/cli/commands/validate)):

```bash
terraform fmt -check
terraform validate
```

---

## 5. Review the Execution Plan

Saves the plan to a file, so that what you review is exactly what is applied. The bucket name is given here and is stored in the plan file:

```bash
terraform plan -var="bucket_name=$BUCKET" -out=s3-bucket-baseline-deployment-01.tfplan
terraform show -no-color s3-bucket-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **3 to add**: the bucket, its versioning and its public access block. Before you go on, read the plan in full with `terraform show s3-bucket-baseline-deployment-01.tfplan`: the status `Enabled`, the four settings `true`, and no bucket policy.

> A saved plan can hold sensitive values and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because it takes the plan file as the approval, and it takes no `-var`, because the plan file holds the bucket name ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)):

```bash
terraform apply s3-bucket-baseline-deployment-01.tfplan
date
```

Expected output of the apply:

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color s3-bucket-baseline-deployment-01.tfplan
Apply complete! Resources: 3 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 3, from terraform state list:
  aws_s3_bucket.platform_baseline_bucket
  aws_s3_bucket_public_access_block.platform_baseline_bucket
  aws_s3_bucket_versioning.platform_baseline_bucket
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> Note the time that `date` prints. AWS recommends to wait 15 minutes after versioning is enabled for the first time before an object is written or deleted ([Enabling versioning on buckets](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)). Step 7 only reads and can start at once; step 8 has to wait.

---

## 7. Verify the Bucket in AWS

### Via AWS CLI

The Region of the bucket:

```bash
aws s3api head-bucket --bucket "$BUCKET" --query BucketRegion --output text
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 2 block I1 -->
```text
$ aws s3api head-bucket --bucket plat-tier2-s3-bucket-baseline-01 --query BucketRegion --output text
us-east-1
result: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The four settings of the bucket's public access block:

```bash
aws s3api get-public-access-block --bucket "$BUCKET" --query PublicAccessBlockConfiguration --output json
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 2 block I2 -->
```text
$ aws s3api get-public-access-block --bucket plat-tier2-s3-bucket-baseline-01 --query PublicAccessBlockConfiguration --output json
{
    "BlockPublicAcls": true,
    "IgnorePublicAcls": true,
    "BlockPublicPolicy": true,
    "RestrictPublicBuckets": true
}
result: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The versioning status:

```bash
aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output text
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 2 block I3 -->
```text
$ aws s3api get-bucket-versioning --bucket plat-tier2-s3-bucket-baseline-01 --query Status --output text
Enabled
result: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The default encryption, which the code does not declare (`docs/design-decisions.md`, decision 3):

```bash
aws s3api get-bucket-encryption --bucket "$BUCKET" --query ServerSideEncryptionConfiguration.Rules --output json
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 2 block I4 -->
```text
$ aws s3api get-bucket-encryption --bucket plat-tier2-s3-bucket-baseline-01 --query ServerSideEncryptionConfiguration.Rules --output json
[
    {
        "ApplyServerSideEncryptionByDefault": {
            "SSEAlgorithm": "AES256"
        },
        "BucketKeyEnabled": false,
        "BlockedEncryptionTypes": {
            "EncryptionType": [
                "SSE-C"
            ]
        }
    }
]
result: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The tags of the bucket, sorted by key:

```bash
aws s3api get-bucket-tagging --bucket "$BUCKET" --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 2 block I5 -->
```text
$ aws s3api get-bucket-tagging --bucket plat-tier2-s3-bucket-baseline-01 --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "plat-tier2-s3-bucket-baseline-01"
    ],
    [
        "Project",
        "tier2-s3-bucket-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
result: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

The bucket policy. There is none, so this command ends with an error, and the error is the expected result (`docs/design-decisions.md`, decision 4):

```bash
aws s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 2 block I6 -->
```text
$ aws s3api get-bucket-policy --bucket plat-tier2-s3-bucket-baseline-01 --query Policy --output text
the read was refused with the error code NoSuchBucketPolicy
result: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 2, block I6.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each label and value was reported by the repository owner. They are a reader's guide; the evidence is the CLI checks.

1. Open the Amazon S3 console. In the left menu, under the heading **Buckets**, choose **General purpose buckets**. The list shows the columns **Name**, **AWS Region** and **Creation date**, with `plat-tier2-s3-bucket-baseline-01` in `US East (N. Virginia) us-east-1`.
2. Choose the name of the bucket. Its page shows the tabs **Objects**, **Metadata**, **Properties**, **Permissions**, **Metrics**, **Management**, **File systems** and **Access Points**.
3. Choose the **Properties** tab. **Bucket overview** shows the **AWS Region** and the **Amazon Resource Name (ARN)** `arn:aws:s3:::plat-tier2-s3-bucket-baseline-01`.
4. Below it, the section **Bucket Versioning** shows **Bucket Versioning** `Enabled` and **Multi-factor authentication (MFA) delete** `Disabled`.
5. Further down, in the section **Tags**, **User-defined tags (4)** shows, under **Key** and **Value - optional**: `ManagedBy` = `terraform`, `Name` = `plat-tier2-s3-bucket-baseline-01`, `Project` = `tier2-s3-bucket-baseline` and `Tier` = `tier2`.
6. The section **Default encryption** shows **Encryption type** `Server-side encryption with Amazon S3 managed keys (SSE-S3)`, **Bucket Key** `Disabled` and **Blocked encryption types** `Server-Side Encryption with Customer-Provided Keys (SSE-C)`.
7. Choose the **Permissions** tab. **Block public access (bucket settings)** shows **Block all public access** `On`. The line **Individual Block Public Access settings for this bucket** below it was not opened during the deployment; the four settings are read by the second CLI check above.
8. Below it, **Bucket policy** shows `No policy to display.`, and **Object Ownership** shows `Bucket owner enforced`.

The versioning and the public access block have no page of their own: they are the sections of points 4 and 7 above.

### Via Terraform Output

```bash
terraform output
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
s3_bucket_name = "plat-tier2-s3-bucket-baseline-01"
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## 8. Prove the Behavior

Four checks with one small text object. They show what the settings of step 7 do for whoever uses the bucket. Wait until 15 minutes have passed since the apply, then make the two files of the test object:

```bash
KEY=plat-test-object.txt
printf 'S3 bucket baseline: the first version.\n' > /tmp/plat-first.txt
printf 'S3 bucket baseline: the second version.\n' > /tmp/plat-second.txt
```

B1 proves that the bucket stores an object and gives it back unchanged. This command asks the upload only for its version ID and keeps it in `FIRST`, so it prints nothing; the deployment's command showed the encryption as well:

```bash
FIRST=$(aws s3api put-object --bucket "$BUCKET" --key "$KEY" --body /tmp/plat-first.txt --content-type text/plain --query VersionId --output text)
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --query ContentLength --output text /tmp/plat-read-back.txt
cmp /tmp/plat-read-back.txt /tmp/plat-first.txt && echo "equal to the first file"
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 3 block B1 -->
```text
$ aws s3api put-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --body first.txt --content-type text/plain --query '[ServerSideEncryption,VersionId]' --output json
[
    "AES256",
    "NvqDI6BrCVRpDj7KicFYqm.xJFumOYu2"
]
$ aws s3api get-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --query ContentLength --output text read-back.txt
74
the file read back equals first.txt, byte for byte: yes
result of B1: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

B2 proves that an overwrite keeps the old version. A plain read gives the second file; a read with the first version ID still gives the first:

```bash
aws s3api put-object --bucket "$BUCKET" --key "$KEY" --body /tmp/plat-second.txt --content-type text/plain --query '[ServerSideEncryption,VersionId]' --output json
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --query ContentLength --output text /tmp/plat-read-back.txt
cmp /tmp/plat-read-back.txt /tmp/plat-second.txt && echo "equal to the second file"
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --version-id "$FIRST" --query ContentLength --output text /tmp/plat-read-back.txt
cmp /tmp/plat-read-back.txt /tmp/plat-first.txt && echo "equal to the first file"
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 3 block B2 -->
```text
$ aws s3api put-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --body second.txt --content-type text/plain --query '[ServerSideEncryption,VersionId]' --output json
[
    "AES256",
    "XwGEI0BmfQGViBq.igXkRpevQxW0pqGB"
]
$ aws s3api get-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --query ContentLength --output text read-back.txt
75
the file read back equals second.txt, byte for byte: yes
$ aws s3api get-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --version-id NvqDI6BrCVRpDj7KicFYqm.xJFumOYu2 --query ContentLength --output text read-back.txt
74
the file read back equals first.txt, byte for byte: yes
result of B2: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

B3 proves that a delete can be undone. The delete names no version, so it adds a delete marker, and the next read fails. Deleting the marker by its own version ID brings the object back ([Deleting Amazon S3 objects](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjects.html)):

```bash
MARKER=$(aws s3api delete-object --bucket "$BUCKET" --key "$KEY" --query VersionId --output text)
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --query ContentLength --output text /tmp/plat-read-back.txt
aws s3api delete-object --bucket "$BUCKET" --key "$KEY" --version-id "$MARKER" --query '[DeleteMarker,VersionId]' --output json
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --query ContentLength --output text /tmp/plat-read-back.txt
cmp /tmp/plat-read-back.txt /tmp/plat-second.txt && echo "equal to the second file"
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 3 block B3 -->
```text
$ aws s3api delete-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --query '[DeleteMarker,VersionId]' --output json
[
    true,
    "FwTTm1f.7AsEvOQD02jor0Hpp5cXeTOZ"
]
$ aws s3api get-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --query ContentLength --output text read-back.txt
the read was refused with the error code NoSuchKey
$ aws s3api delete-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --version-id FwTTm1f.7AsEvOQD02jor0Hpp5cXeTOZ --query '[DeleteMarker,VersionId]' --output json
[
    true,
    "FwTTm1f.7AsEvOQD02jor0Hpp5cXeTOZ"
]
$ aws s3api get-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --query ContentLength --output text read-back.txt
75
the file read back equals second.txt, byte for byte: yes
result of B3: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

B4 proves that a stranger cannot read the object. The read with credentials comes first and shows that the object is there, so the refusal that follows is not about a missing object:

```bash
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --query ContentLength --output text /tmp/plat-read-back.txt
curl -s -o /tmp/plat-b4-body -w '%{http_code} %{content_type}\n' "https://$BUCKET.s3.us-east-1.amazonaws.com/$KEY"
grep -o '<Code>[A-Za-z]*</Code>' /tmp/plat-b4-body
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 3 block B4 -->
```text
$ aws s3api get-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --query ContentLength --output text read-back.txt
75
the file read back equals second.txt, byte for byte: yes
request: GET /plat-test-object.txt at the REST endpoint, host plat-tier2-s3-bucket-baseline-01.s3.us-east-1.amazonaws.com, scheme https, no credentials
answer: status 403, content type application/xml, 243 bytes
error code in the answer: AccessDenied
result of B4: PASS
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 3, block B4.*
<!-- /evidence -->

> B4 shows that the read is refused, not which setting refuses it. The bucket has no policy that would allow the read (step 7), and its public access block is on as well. It proves that a stranger cannot read; what a user of your account may do is decided by IAM.

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see 3 addresses. The list the state held in deployment-01, read directly after the apply, is in the output of step 6; the list read directly before the destroy is in the output of step 10.

---

## 10. Destroy the Infrastructure

Removes every version of the test object, then the three resources. A bucket can be deleted only when it is empty, and with versioning all object versions must be deleted first ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). A delete with no version ID would only add a delete marker, so each version is deleted by its ID. The code sets no `force_destroy`, so Terraform does not do this for you (`docs/design-decisions.md`, decision 7).

Look at everything the bucket holds before you delete anything:

```bash
aws s3api list-object-versions --bucket "$BUCKET" --query '{Versions:Versions[].[Key,VersionId],DeleteMarkers:DeleteMarkers[].[Key,VersionId]}' --output json
```

Delete the versions and delete markers of the test object, and of nothing else:

```bash
aws s3api list-object-versions --bucket "$BUCKET" --prefix plat-test-object.txt \
  --query "[Versions,DeleteMarkers][] | [?Key=='plat-test-object.txt'].[Key,VersionId]" --output text |
while read -r NAME ID; do
  aws s3api delete-object --bucket "$BUCKET" --key "$NAME" --version-id "$ID" --query VersionId --output text
done
```

> This cannot be undone: a version deleted by its ID is gone for good ([Deleting object versions from a versioning-enabled bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjectVersions.html)). If the first command shows a key you did not put there, stop and look at it.

Run the first command again. Both lists must be `null`. Then destroy:

```bash
terraform destroy -var="bucket_name=$BUCKET"
```

Expected output of the emptying and the destroy:

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the commands of this block after one typed yes given to the script
first every version and every delete marker of the test object was removed, and the whole bucket was read again:
$ aws s3api list-object-versions --bucket plat-tier2-s3-bucket-baseline-01 --query '{Versions:Versions[].[Key,VersionId],DeleteMarkers:DeleteMarkers[].[Key,VersionId]}' --output json
{
    "Versions": [
        [
            "plat-test-object.txt",
            "XwGEI0BmfQGViBq.igXkRpevQxW0pqGB"
        ],
        [
            "plat-test-object.txt",
            "NvqDI6BrCVRpDj7KicFYqm.xJFumOYu2"
        ]
    ],
    "DeleteMarkers": null
}
$ aws s3api delete-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --version-id XwGEI0BmfQGViBq.igXkRpevQxW0pqGB --query VersionId --output text
XwGEI0BmfQGViBq.igXkRpevQxW0pqGB
$ aws s3api delete-object --bucket plat-tier2-s3-bucket-baseline-01 --key plat-test-object.txt --version-id NvqDI6BrCVRpDj7KicFYqm.xJFumOYu2 --query VersionId --output text
NvqDI6BrCVRpDj7KicFYqm.xJFumOYu2
$ aws s3api list-object-versions --bucket plat-tier2-s3-bucket-baseline-01 --query '{Versions:Versions[].[Key,VersionId],DeleteMarkers:DeleteMarkers[].[Key,VersionId]}' --output json
{
    "Versions": null,
    "DeleteMarkers": null
}
then the destroy:
$ terraform destroy -input=false -no-color -auto-approve
Destroy complete! Resources: 3 destroyed.
resource addresses in the state directly before the destroy, 3, from terraform state list:
  aws_s3_bucket.platform_baseline_bucket
  aws_s3_bucket_public_access_block.platform_baseline_bucket
  aws_s3_bucket_versioning.platform_baseline_bucket
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and the bucket was read as absent
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. The first command must end with the error code 404. The second lists the buckets of the account; for each name it returns, the third must not answer `tier2-s3-bucket-baseline`:

```bash
aws s3api head-bucket --bucket "$BUCKET"
aws s3api list-buckets --query 'Buckets[].Name' --output json
aws s3api get-bucket-tagging --bucket <a-bucket-name> --query "TagSet[?Key=='Project'].Value|[0]" --output text
```

<!-- evidence: s3-bucket-baseline-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy
the bucket plat-tier2-s3-bucket-baseline-01: absent
a bucket of the account with the tag Project = tier2-s3-bucket-baseline: absent
the local state lists no resource: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent at the first read and were repeated until they were: none
result of the cleanup: PASS, nothing of this deployment is left
```
*Source: `docs/evidence/s3-bucket-baseline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> After the destroy the bucket name is free, and another AWS account can create a bucket of that name and receive requests meant for the deleted one ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). Where a name must be kept, the page recommends emptying the bucket and keeping it.

**Cost control:** this deployment was planned with rates read from the AWS Price List service for `us-east-1` before the apply: USD 0.023 per GB-month of standard storage, USD 0.005 per 1,000 PUT, COPY, POST or LIST requests, and USD 0.004 per 10,000 GET and all other requests. Rates change, so read them again before you rely on them. At those rates two versions of an object of under 100 bytes and a few dozen requests come to well under one cent. The cost to watch in a bucket that stays is the versions: each one is charged as a whole object ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)).

---

## Optional: Another Region or Project Tag

All variables can be overridden with the `-var` flag:

```bash
terraform plan \
  -var="bucket_name=$BUCKET" \
  -var="aws_region=us-west-2" \
  -var="project_name=tier2-s3-bucket-baseline-dev" \
  -out=s3-bucket-baseline-deployment-01.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
bucket_name  = "<your-bucket-name>"
aws_region   = "us-west-2"
project_name = "tier2-s3-bucket-baseline-dev"
```

The address of the anonymous read in step 8 carries the Region, so change it there as well. The cleanup check of step 10 looks for the default value of the `Project` tag; change it if you change `project_name`.
