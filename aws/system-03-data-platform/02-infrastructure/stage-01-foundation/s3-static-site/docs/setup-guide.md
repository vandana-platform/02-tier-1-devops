# Setup Guide: S3 Static Site

Step-by-step instructions to deploy, verify, and tear down the S3 Static Site using Terraform.

This module provisions an Amazon S3 bucket with static website hosting, its public access block and a bucket policy that lets everyone read its objects. It demonstrates how static content is served from object storage as Infrastructure as Code as part of the Data Platform foundation.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/s3-static-site-deployment-01.txt` and followed by its source. The account ID would be masked as `<AWS_ACCOUNT_ID>`; no line of this deployment's output holds one, because the ARN of an S3 bucket carries no account ID. The bucket name `plat-tier2-s3-static-site-01` and its two endpoints are the deployment's own and are shown. In your account the bucket name is the one you choose, and the endpoints carry that name. The two test pages that step 7 makes are shorter than the deployment's, so the sizes and content lengths in your output differ from those shown. The deployment's scripts added `-input=false` and `-no-color` to the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The behavior checks of step 9 were sent by the deployment's script as plain HTTP requests with no credentials, so their blocks begin with the word request and not with a command. The two `grep` lines of step 5, the `curl`, `cmp` and `grep` lines of step 9 and the three commands that confirm the cleanup in step 11 are this guide's way to the same reads; nobody ran them in deployment-01.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| A bucket name | Unique across all AWS accounts; see the [naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html) |
| Permissions | In Amazon S3, for one bucket: create, read, tag and delete the bucket; put, read and delete its website configuration, its public access block and its bucket policy; read its policy status and its versioning status; put, list and delete objects. For the cleanup check also listing the buckets of the account |
| `curl` | Any version, for the checks of step 9 |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-03-data-platform/02-infrastructure/stage-01-foundation/s3-static-site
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

<!-- evidence: s3-static-site-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 1, block VERSIONS.*
<!-- /evidence -->

---

## 4. Validate the Configuration

Checks formatting, syntax and internal consistency without contacting AWS:

```bash
terraform fmt -check
terraform validate
```

---

## 5. Review the Execution Plan

Saves the plan to a file, so that what you review is exactly what is applied. The bucket name is given here and is stored in the plan file:

```bash
terraform plan -var="bucket_name=$BUCKET" -out=s3-static-site-deployment-01.tfplan
terraform show -no-color s3-static-site-deployment-01.tfplan | grep -E '^  # |^Plan:'
terraform show -no-color s3-static-site-deployment-01.tfplan | grep -A 16 'aws_s3_bucket_policy.static_site will be created'
```

You should see **4 to add**: the bucket, its website configuration, its public access block and its policy. Read the policy in the plan before you go on: one statement, the principal `*`, the action `s3:GetObject`, and the objects of your bucket as the resource. That statement makes the content of the bucket readable to everyone (`docs/design-decisions.md`, decisions 2, 3 and 4).

> A saved plan can hold sensitive values and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because the plan was already reviewed, and it takes no `-var`, because the plan file holds the bucket name:

```bash
terraform apply s3-static-site-deployment-01.tfplan
```

Expected output:

<!-- evidence: s3-static-site-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color s3-static-site-deployment-01.tfplan
Apply complete! Resources: 4 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 4, from terraform state list:
  aws_s3_bucket.static_site
  aws_s3_bucket_policy.static_site
  aws_s3_bucket_public_access_block.static_site
  aws_s3_bucket_website_configuration.static_site
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> From this moment anyone can read every object that is put into the bucket, without signing in. The bucket is empty until step 7. Put nothing private into it, and go on to step 11 in the same sitting.

---

## 7. Upload the Test Pages

The code creates an empty site (`docs/design-decisions.md`, decision 12). Two small pages, one line of plain text each, give the checks something to read. They are a test fixture: step 11 removes them before the destroy.

```bash
printf 'S3 static site: the index document of the test fixture.\n' > index.html
printf 'S3 static site: the error document of the test fixture.\n' > error.html
aws s3api put-object --bucket "$BUCKET" --key index.html --body index.html --content-type text/html --query ServerSideEncryption --output text
aws s3api put-object --bucket "$BUCKET" --key error.html --body error.html --content-type text/html --query ServerSideEncryption --output text
aws s3api list-objects-v2 --bucket "$BUCKET" --query 'Contents[].[Key,Size]' --output json
```

What deployment-01 uploaded, and what the bucket then held. The two files of the deployment had another line of text, of 71 bytes each:

<!-- evidence: s3-static-site-deployment-01.txt section 1 block FIXTURE -->
```text
two test objects, uploaded after the apply and removed before the destroy; one line of plain text each
the script ran the two uploads inside the folder that holds the two files
$ aws s3api put-object --bucket plat-tier2-s3-static-site-01 --key index.html --body index.html --content-type text/html --query ServerSideEncryption --output text
AES256
$ aws s3api put-object --bucket plat-tier2-s3-static-site-01 --key error.html --body error.html --content-type text/html --query ServerSideEncryption --output text
AES256
$ aws s3api list-objects-v2 --bucket plat-tier2-s3-static-site-01 --query 'Contents[].[Key,Size]' --output json
[
    [
        "error.html",
        71
    ],
    [
        "index.html",
        71
    ]
]
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 1, block FIXTURE.*
<!-- /evidence -->

> Each upload answered `AES256`: Amazon S3 encrypts every new object with SSE-S3 as the base level of encryption ([Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html)). The code sets no encryption of its own. Step 9 compares against the two files, so keep them until then and remove them from the project folder after step 9; they are not part of the repository.

---

## 8. Verify the Bucket and the Website in AWS

### Via AWS CLI

The website configuration, with its index document and its error document:

```bash
aws s3api get-bucket-website --bucket "$BUCKET" --query '{Index:IndexDocument.Suffix,Error:ErrorDocument.Key}' --output json
```

<!-- evidence: s3-static-site-deployment-01.txt section 2 block I1 -->
```text
$ aws s3api get-bucket-website --bucket plat-tier2-s3-static-site-01 --query '{Index:IndexDocument.Suffix,Error:ErrorDocument.Key}' --output json
{
    "Index": "index.html",
    "Error": "error.html"
}
result: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The bucket policy as Amazon S3 holds it:

```bash
aws s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text
```

<!-- evidence: s3-static-site-deployment-01.txt section 2 block I2 -->
```text
$ aws s3api get-bucket-policy --bucket plat-tier2-s3-static-site-01 --query Policy --output text
{"Version":"2012-10-17","Statement":[{"Sid":"PublicReadGetObject","Effect":"Allow","Principal":"*","Action":"s3:GetObject","Resource":"arn:aws:s3:::plat-tier2-s3-static-site-01/*"}]}
result: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The four settings of the bucket's public access block:

```bash
aws s3api get-public-access-block --bucket "$BUCKET" --query PublicAccessBlockConfiguration --output json
```

<!-- evidence: s3-static-site-deployment-01.txt section 2 block I3 -->
```text
$ aws s3api get-public-access-block --bucket plat-tier2-s3-static-site-01 --query PublicAccessBlockConfiguration --output json
{
    "BlockPublicAcls": true,
    "IgnorePublicAcls": true,
    "BlockPublicPolicy": false,
    "RestrictPublicBuckets": false
}
result: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

Whether Amazon S3 counts the bucket's policy as public:

```bash
aws s3api get-bucket-policy-status --bucket "$BUCKET" --query PolicyStatus.IsPublic --output json
```

<!-- evidence: s3-static-site-deployment-01.txt section 2 block I4 -->
```text
$ aws s3api get-bucket-policy-status --bucket plat-tier2-s3-static-site-01 --query PolicyStatus.IsPublic --output json
true
result: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The tags of the bucket, sorted by key:

```bash
aws s3api get-bucket-tagging --bucket "$BUCKET" --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
```

<!-- evidence: s3-static-site-deployment-01.txt section 2 block I5 -->
```text
$ aws s3api get-bucket-tagging --bucket plat-tier2-s3-static-site-01 --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "plat-tier2-s3-static-site-01"
    ],
    [
        "Project",
        "tier2-s3-static-site"
    ],
    [
        "Tier",
        "tier2"
    ]
]
result: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each value was confirmed by the repository owner. They are a reader's guide; the evidence is the CLI checks.

1. Open the Amazon S3 console and open the bucket `plat-tier2-s3-static-site-01` from the list of buckets. The page shows the tabs **Objects**, **Metadata**, **Properties**, **Permissions**, **Metrics**, **Management**, **File systems** and **Access Points**.
2. On the **Objects** tab, **Objects (2)** lists `error.html` and `index.html`, each with the type `html`, the size `71.0 B` and the storage class `Standard`.
3. Choose the **Properties** tab. **Bucket overview** shows the AWS Region `US East (N. Virginia) us-east-1` and the Amazon Resource Name (ARN) `arn:aws:s3:::plat-tier2-s3-static-site-01`. **Bucket Versioning** shows `Disabled`.
4. The section **User-defined tags (4)** shows, under **Key** and **Value - optional**: `ManagedBy` = `terraform`, `Name` = `plat-tier2-s3-static-site-01`, `Project` = `tier2-s3-static-site` and `Tier` = `tier2`.
5. At the bottom of the **Properties** tab, **Static website hosting** shows **S3 static website hosting** `Enabled`, **Hosting type** `Bucket hosting`, and under **Bucket website endpoint** the address `http://plat-tier2-s3-static-site-01.s3-website-us-east-1.amazonaws.com`.
6. Choose the **Permissions** tab. **Permissions overview** shows **Access finding** and a link **View analyzer for us-east-1**. It did not show the word Public, and the page carried no label Publicly accessible.
7. Below it, **Block public access (bucket settings)** shows **Block all public access** `Off`. Open **Individual Block Public Access settings for this bucket**: the two lines that name access control lists (ACLs) are ticked, and the two lines that name bucket or access point policies are not ticked.
8. Below it, **Bucket policy** shows the JSON of the policy: the `Sid` `PublicReadGetObject`, the `Effect` `Allow`, the `Principal` `*`, the `Action` `s3:GetObject` and the `Resource` `arn:aws:s3:::plat-tier2-s3-static-site-01/*`.

The website configuration, the public access block and the policy have no page of their own: they are the sections of points 5, 7 and 8 above. Whether the bucket is public is not read from the console here; CLI check I4 shows it.

### Via Terraform Output

```bash
terraform output
```

<!-- evidence: s3-static-site-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
bucket_name = "plat-tier2-s3-static-site-01"
website_endpoint = "plat-tier2-s3-static-site-01.s3-website-us-east-1.amazonaws.com"
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## 9. Prove the Behavior

The four checks are requests with no credentials at all, as a visitor's browser would send them. B1 and B2 go to the website endpoint, over HTTP. B3 and B4 go to the REST API endpoint of the bucket, over HTTPS, so that a refusal comes from the bucket's permissions and not from the website endpoint, which takes only GET and HEAD on objects ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). The deployment's script sent each request itself and kept the status, the content type, the length, whether the body equals the uploaded file and, for a refusal, the error code.

```bash
SITE="http://$(terraform output -raw website_endpoint)"
REST="https://$BUCKET.s3.us-east-1.amazonaws.com"
```

B1 proves that the site is served: the root of the site returns the index document.

```bash
curl -s -o /tmp/b1-body -w '%{http_code} %{content_type}\n' "$SITE/"
cmp /tmp/b1-body index.html && echo "the body equals index.html"
```

<!-- evidence: s3-static-site-deployment-01.txt section 3 block B1 -->
```text
request: GET / at the website endpoint, host plat-tier2-s3-static-site-01.s3-website-us-east-1.amazonaws.com, scheme http, no credentials
answer: status 200, content type text/html, 71 bytes
the body equals the uploaded index.html, byte for byte: yes
reads made until this answer: 1
result of B1: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

B2 proves the error document: a key the bucket does not hold returns the error document, with an error status. In deployment-01 that status was 404.

```bash
curl -s -o /tmp/b2-body -w '%{http_code} %{content_type}\n' "$SITE/plat-no-such-object.html"
cmp /tmp/b2-body error.html && echo "the body equals error.html"
```

<!-- evidence: s3-static-site-deployment-01.txt section 3 block B2 -->
```text
request: GET /plat-no-such-object.html at the website endpoint, host plat-tier2-s3-static-site-01.s3-website-us-east-1.amazonaws.com, scheme http, no credentials
the bucket holds no object of that key
answer: status 404, content type text/html, 71 bytes
the body equals the uploaded error.html, byte for byte: yes
reads made until this answer: 1
result of B2: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

B3 proves that the public cannot write: an upload with no credentials is refused.

```bash
curl -s -o /tmp/b3-body -w '%{http_code} %{content_type}\n' -X PUT --data-binary 'a write with no credentials' "$REST/plat-b3-anonymous-write.txt"
grep -o '<Code>[A-Za-z]*</Code>' /tmp/b3-body
```

<!-- evidence: s3-static-site-deployment-01.txt section 3 block B3 -->
```text
request: PUT /plat-b3-anonymous-write.txt at the REST endpoint, host plat-tier2-s3-static-site-01.s3.us-east-1.amazonaws.com, scheme https, no credentials, a body of one line
answer: status 403, content type application/xml, 243 bytes
error code in the answer: AccessDenied
result of B3: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

B4 proves that the public cannot list the bucket: a GET of the bucket's root at the REST API endpoint, which is a listing, is refused.

```bash
curl -s -o /tmp/b4-body -w '%{http_code} %{content_type}\n' "$REST/"
grep -o '<Code>[A-Za-z]*</Code>' /tmp/b4-body
```

<!-- evidence: s3-static-site-deployment-01.txt section 3 block B4 -->
```text
request: GET / at the REST endpoint, host plat-tier2-s3-static-site-01.s3.us-east-1.amazonaws.com, scheme https, no credentials: a listing of the bucket
answer: status 403, content type application/xml, 243 bytes
error code in the answer: AccessDenied
result of B4: PASS
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 3, block B4.*
<!-- /evidence -->

> If B3 ever answers with a status of the 2XX class, the bucket holds an object that a stranger could have put there. Stop, look at the bucket policy, and do not destroy until you know what is in the bucket. The two AWS pages on a missing key do not say the same: [Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html) lists 404 for a key that does not exist at the website endpoint, and [GetObject](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html) describes 403 for a caller without `s3:ListBucket` at the REST API. B2 is a request to the website endpoint, and it returned 404.

---

## 10. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see 4 addresses. The list the state held in deployment-01, read directly after the apply, is in the output of step 6; the list read directly before the destroy is in the output of step 11.

---

## 11. Destroy the Infrastructure

Removes the two test pages, then the policy, the public access block, the website configuration and the bucket. A bucket can be deleted only when it is empty ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)), and the code sets no `force_destroy`, so the objects go first. Read the versioning status before you delete: in a bucket with versioning, all object versions must be deleted before the bucket can be deleted ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)), and the two deletes below name no version. The code turns versioning on nowhere, and in deployment-01 the status read `None`.

```bash
aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output text
aws s3api delete-object --bucket "$BUCKET" --key index.html --query DeleteMarker --output text
aws s3api delete-object --bucket "$BUCKET" --key error.html --query DeleteMarker --output text
aws s3api list-objects-v2 --bucket "$BUCKET" --query 'Contents[].Key' --output json
terraform destroy -var="bucket_name=$BUCKET"
```

Expected output:

<!-- evidence: s3-static-site-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the commands of this block after one typed yes given to the script
first the two test objects were removed and the whole bucket was read again:
$ aws s3api get-bucket-versioning --bucket plat-tier2-s3-static-site-01 --query Status --output text
None
$ aws s3api delete-object --bucket plat-tier2-s3-static-site-01 --key index.html --query DeleteMarker --output text
None
$ aws s3api delete-object --bucket plat-tier2-s3-static-site-01 --key error.html --query DeleteMarker --output text
None
$ aws s3api list-objects-v2 --bucket plat-tier2-s3-static-site-01 --query 'Contents[].Key' --output json
null
$ aws s3api list-object-versions --bucket plat-tier2-s3-static-site-01 --query '{Versions:length(Versions||`[]`),DeleteMarkers:length(DeleteMarkers||`[]`)}' --output json
{
    "Versions": 0,
    "DeleteMarkers": 0
}
then the destroy:
$ terraform destroy -input=false -no-color -auto-approve -var bucket_name=plat-tier2-s3-static-site-01
Destroy complete! Resources: 4 destroyed.
resource addresses in the state directly before the destroy, 4, from terraform state list:
  aws_s3_bucket.static_site
  aws_s3_bucket_policy.static_site
  aws_s3_bucket_public_access_block.static_site
  aws_s3_bucket_website_configuration.static_site
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and the bucket was read as absent
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

> If the listing after the two deletes shows any key, stop: something is in the bucket that this guide did not put there. Look at it before anything is deleted.

Then confirm that nothing is left. The first command must end with the error code 404. The second lists the buckets of the account; for each name it returns, the third must not answer `tier2-s3-static-site`:

```bash
aws s3api head-bucket --bucket "$BUCKET"
aws s3api list-buckets --query 'Buckets[].Name' --output json
aws s3api get-bucket-tagging --bucket <a-bucket-name> --query "TagSet[?Key=='Project'].Value|[0]" --output text
```

<!-- evidence: s3-static-site-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy
the bucket plat-tier2-s3-static-site-01: absent
a bucket of the account with the tag Project = tier2-s3-static-site: absent
the local state lists no resource: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent at the first read and were repeated until they were: none
result of the cleanup: PASS, nothing of this deployment is left
```
*Source: `docs/evidence/s3-static-site-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> After the destroy the bucket name is free again, and another AWS account can create a bucket of that name and receive requests meant for the deleted one ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). Do not leave links to the old endpoint anywhere.

**Cost control:** a bucket is charged for storage and for requests. The rates this deployment was planned with were read from the AWS Price List service for `us-east-1` before the apply: USD 0.023 per GB-month of standard storage, USD 0.005 per 1,000 PUT, COPY, POST or LIST requests, and USD 0.004 per 10,000 GET requests. Check them against [Amazon S3 pricing](https://aws.amazon.com/s3/pricing/) before you rely on them. Two objects of 71 bytes and a few dozen requests come to well under one cent. The reason to destroy in the same sitting is less the cost than the exposure: the reads of strangers, and their 404s that the error document answers, are billed to the bucket owner. A request refused with `AccessDenied` (403) that comes from outside the owner's account or organization is not charged, and the page lists further error codes that are not billed ([Billing for Amazon S3 error responses](https://docs.aws.amazon.com/AmazonS3/latest/userguide/ErrorCodeBilling.html)).

---

## Optional: Another Region or Project Tag

All variables can be overridden with the `-var` flag:

```bash
terraform plan \
  -var="bucket_name=$BUCKET" \
  -var="aws_region=us-west-2" \
  -var="project_name=tier2-s3-static-site-dev" \
  -out=s3-static-site-deployment-01.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
bucket_name  = "<your-bucket-name>"
aws_region   = "us-west-2"
project_name = "tier2-s3-static-site-dev"
```

The website endpoint carries the Region, so `REST` in step 9 must name the same Region. The cleanup check of step 11 looks for the default value of the `Project` tag; change it if you change `project_name`.
