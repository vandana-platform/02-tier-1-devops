# Design Decisions: S3 Static Site

This document records the key design decisions made during the implementation of the S3 Static Site module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. Static Website Hosting with Fixed Index and Error Documents

**Decision:** `main.tf` turns on static website hosting for the bucket with `aws_s3_bucket_website_configuration`, and writes the two document names into the code: the index document `index.html` and the error document `error.html`.

**Rationale:**
- With website hosting on, the bucket gets a website endpoint of its own beside the REST API endpoint, and a request for the root of the site returns the index document and not a list of keys ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). That is the outcome this project is for.
- The index document name must exactly match the file that is uploaded ([Tutorial: Configuring a static website on Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/HostingWebsiteOnS3Setup.html)), and the error document is what Amazon S3 returns for errors of the 4XX class ([Enabling website hosting](https://docs.aws.amazon.com/AmazonS3/latest/userguide/EnableWebsiteHosting.html)). Two fixed names keep the code and the content in step without two more variables.
- `outputs.tf` returns the website endpoint, so a reader does not have to build the address by hand.
- In deployment-01 the website endpoint returned the index document for the root of the site with status 200, and the error document with status 404 for a key the bucket did not hold (evidence section 3, blocks B1 and B2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The site answers at an address of its own with an index page and an error page | The website endpoint does not support SSL connections ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)) |
| No variables to set for the two names | Another entry page needs an edit of `main.tf` |

**Comparison: the two endpoints of the bucket:**

| | Website endpoint (what `main.tf` adds) | REST API endpoint | Source |
|---|---|---|---|
| Content it serves | Only publicly readable content | Public and private content | [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html) |
| Requests | Only GET and HEAD on objects | All bucket and object operations | [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html) |
| A request for the root of the bucket | The index document | A list of the object keys | [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html) |
| An error | An HTML document | An XML error response | [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html) |
| SSL | Not supported | Supported | [Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html) |
| In this project | `aws_s3_bucket_website_configuration.static_site` | Exists for every bucket; the code adds nothing to it | `main.tf` |

**When to change:** When several sites with different entry pages use this code. Then make the two names variables with these defaults.

---

## 2. Public Read Through the Bucket Policy: `s3:GetObject` for Everyone

**Decision:** The bucket policy in `main.tf` has one statement. It allows the action `s3:GetObject` to the principal `"*"`, that is to everyone, on every object of the bucket, and nothing else.

**Rationale:**
- A website endpoint serves only publicly readable content ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). AWS gives exactly this statement as the bucket policy for a public website ([Setting permissions for website access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteAccessPermissionsReqd.html)).
- AWS advises that the policy of a static website allows only `s3:GetObject`, so that visitors can neither list the bucket nor add content ([Access control in Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-management.html)). The statement in `main.tf` names that one action.
- This is the first of the three public permissions of this project. The other two are decisions 3 and 4.
- In deployment-01 the policy read back from AWS was this one statement (evidence section 2, block I2). An anonymous read succeeded (evidence section 3, block B1), and an anonymous write and an anonymous listing were each refused with status 403 and the error code `AccessDenied` (evidence section 3, blocks B3 and B4).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A browser reads the site with no signing and no credentials | Anyone who knows or guesses an object key can read that object while the bucket exists |
| One statement with one action is easy to review | Nothing private may ever be stored in this bucket |

**Production mitigations:**
1. Keep the bucket private and serve it through Amazon CloudFront with origin access control. AWS names this as the way to host a static website with all four Block Public Access settings on ([Tutorial: Configuring a static website on Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/HostingWebsiteOnS3Setup.html)).
2. A bucket of its own for public content, apart from every other data set.

---

## 3. `block_public_policy` Set to False

**Decision:** `aws_s3_bucket_public_access_block.static_site` in `main.tf` sets `block_public_policy = false`.

**Rationale:**
- When this setting is on, Amazon S3 rejects a bucket policy that allows public access ([PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html)). The statement of decision 2 could then not be written.
- All four settings are on for a new bucket by default ([Getting started with Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/GetStartedWithS3.html)), so the code has to switch this one off in so many words. It is a line a reviewer can see, not a default nobody chose.
- This is the second of the three public permissions of this project.
- In deployment-01 the apply attached the policy (evidence section 1, block APPLY), and the setting read back as false (evidence section 2, block I3).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The public policy of decision 2 can be attached | A later change to the policy that opens more than reading objects would not be stopped by this setting |
| The opening is one named line in the code | A guard that AWS recommends to keep on is off for this bucket ([Getting started with Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/GetStartedWithS3.html)) |

**When to change:** When the site moves behind CloudFront (decision 2, mitigation 1). Then set it to true together with decision 4.

---

## 4. `restrict_public_buckets` Set to False

**Decision:** `aws_s3_bucket_public_access_block.static_site` in `main.tf` sets `restrict_public_buckets = false`.

**Rationale:**
- When this setting is on, access to a bucket with a public policy is limited to AWS service principals and authorized users of the bucket owner's account ([PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html)). The policy of decision 2 would be stored and still let no anonymous visitor in.
- Amazon S3 applies the most restrictive combination of the settings of the bucket and of the account ([Setting permissions for website access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteAccessPermissionsReqd.html)). The code sets the bucket's settings only; the account's are not its business.
- This is the third of the three public permissions of this project.
- In deployment-01 the setting read back as false (evidence section 2, block I3), and Amazon S3 reported the bucket's policy status as public (evidence section 2, block I4).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Anonymous visitors reach the objects the policy opens | The bucket is public in fact, not only in its policy text |
| Works without a change to the account | An account whose own setting is on blocks the site whatever this code says |

**When to change:** With decision 3: both go back to true when the bucket is no longer read directly by the public.

---

## 5. The Two ACL Settings Stay On

**Decision:** `aws_s3_bucket_public_access_block.static_site` in `main.tf` sets `block_public_acls = true` and `ignore_public_acls = true`.

**Rationale:**
- These two settings concern access control lists only: the first makes requests fail that carry a public ACL, the second makes Amazon S3 ignore public ACLs on the bucket and its objects ([PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html)). The site is opened by a bucket policy (decision 2) and uses no ACL.
- So public access has exactly one way in, the statement of decision 2, and a public ACL set by mistake on an object has no effect.
- AWS's own walkthrough turns all four settings off for a website ([Setting permissions for website access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteAccessPermissionsReqd.html)). This code turns off only the two the policy needs.
- In deployment-01 both settings read back as true (evidence section 2, block I3), and the anonymous reads of the site worked with them on (evidence section 3, blocks B1 and B2).

**Comparison: the four settings of the public access block:**

| Setting | In `main.tf` | What it does when it is on | Source |
|---|---|---|---|
| `block_public_acls` | true | Requests that carry a public ACL fail | [PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html) |
| `ignore_public_acls` | true | Public ACLs on the bucket and its objects are ignored | [PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html) |
| `block_public_policy` | false (decision 3) | A bucket policy that allows public access is rejected | [PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html) |
| `restrict_public_buckets` | false (decision 4) | A bucket with a public policy is limited to AWS service principals and authorized users of the account | [PublicAccessBlockConfiguration](https://docs.aws.amazon.com/AmazonS3/latest/API/API_PublicAccessBlockConfiguration.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One way in for the public, and it is in the code | Objects owned by another account cannot be opened by an ACL, which is the only way AWS gives for such objects ([Setting permissions for website access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteAccessPermissionsReqd.html)) |
| A public ACL set by mistake changes nothing | Differs from the AWS walkthrough, so a reader comparing the two must read this decision |

**When to change:** Only if the bucket must serve objects that another account owns. Then that need is reviewed by itself.

---

## 6. Explicit `depends_on` from the Policy to the Public Access Block

**Decision:** `aws_s3_bucket_policy.static_site` in `main.tf` declares `depends_on = [aws_s3_bucket_public_access_block.static_site]`.

**Rationale:**
- The policy can only be written after `block_public_policy` is off (decision 3). The policy resource uses no attribute of the public access block, so Terraform cannot see that order by itself.
- `depends_on` is the meta-argument for a dependency Terraform cannot infer: Terraform completes all operations on the named resource before it works on the resource that declares it ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on), [resource block reference](https://developer.hashicorp.com/terraform/language/block/resource)).
- In deployment-01 the apply created all four resources without an error (evidence section 1, block APPLY). The evidence file does not record the order in which they were created, so the order itself rests on the code and on the linked pages.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The apply does not depend on which call happens to finish first | One line whose reason is not visible in the code itself |
| The order is stated where the policy is declared | The two resources are no longer created side by side |

**When to change:** When the public policy goes (decision 2, mitigation 1). Then the line goes with it.

---

## 7. The Policy's Resource Written from the Bucket Name

**Decision:** The statement in `main.tf` names its resource as `"arn:aws:s3:::${var.bucket_name}/*"`, built from the variable `bucket_name`, and not from the bucket resource's `arn` attribute.

**Rationale:**
- The whole policy is then known when the plan is made, because every value in it comes from the code or from a variable. A plan that is reviewed before a bucket is made public should show the statement it will attach, with its principal, its action and its resource.
- The ARN of an object is `arn:${Partition}:s3:::${BucketName}/${ObjectName}` ([Actions, resources, and condition keys for Amazon S3](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazons3.html)). It holds no account number and no Region, so the bucket name is all it needs.
- The bucket is named twice in the policy resource, once by its `bucket` argument and once inside this string. Both come from the same variable, so they cannot differ.
- The apply of deployment-01 ran a saved plan file (evidence section 1, block APPLY), and the policy read back afterwards carried the resource in this form (evidence section 2, block I2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The plan shows the public statement in full before anything exists | The form of the ARN is written by hand in the code |
| No value in the policy waits for the apply | The partition is fixed to `aws`. AWS has other partitions, such as `aws-cn` and `aws-us-gov` ([General purpose buckets overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingBucket.html)), where this line must be changed |

**When to change:** When the code must run in another partition. Then take the partition from the `aws_partition` data source.

---

## 8. `bucket_name` Is Required and Has No Default

**Decision:** `variables.tf` declares `bucket_name` as a string with no default, so the caller has to give the name.

**Rationale:**
- A general purpose bucket lives in a global namespace: its name must be unique across all AWS accounts in all Regions of a partition, and once it is taken nobody else can create it ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html), [General purpose buckets overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingBucket.html)). A default in public code would work for one reader at most.
- When a variable has no default and no value is given, Terraform prompts for one before it generates a plan ([Use input variables to add module arguments](https://developer.hashicorp.com/terraform/language/values/variables)). The option `-input=false` turns that prompt off for use in automation ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)).
- A saved plan file holds the plan options, the input variables among them ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)). So the name is given when the plan is made, and the apply of the saved plan takes no `-var`: the apply command of deployment-01 has none (evidence section 1, block APPLY). The destroy makes a plan of its own and was given the name with `-var` (evidence section 4, block DESTROY).
- The name is also the `Name` tag of the bucket and part of the policy's resource (decision 7), so one value sets all three.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No reader collides with a name written in the repository | A plan and a destroy each need the name: by `-var`, by a variable file that is never committed, or at the prompt |
| The requirement is visible in `variables.tf` | A run with `-input=false` and no name cannot be answered at a prompt |

**Recommended next step:** For several environments, build the name from a prefix and the environment, so that the caller passes one short value.

---

## 9. Tags Through the Provider's Default Tags

**Decision:** `Project`, `Tier` and `ManagedBy` are set once, in `default_tags` in `provider.tf`. The bucket sets only its own `Name` in `main.tf`.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. A tag set on a resource overrides a default tag of the same name ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)).
- The value of `Project` is the variable `project_name` in `variables.tf`, with the default `tier2-s3-static-site`, so the bucket is found by one tag.
- In deployment-01 the bucket carried exactly these four tags: `ManagedBy`, `Name`, `Project` and `Tier` (evidence section 2, block I5). The other three resources have no `tags` argument in `main.tf`.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One place to change a common tag | A reader must look in `provider.tf` to see all the tags of the bucket |
| The cleanup can search by the `Project` tag | A resource that cannot be tagged is not found that way |

**When to change:** When different resources need different owners or cost centers. Then add those tags per resource.

---

## 10. Local State, No Backend

**Decision:** The `terraform` block in `versions.tf` declares no backend, and no other file does. State is the file `terraform.tfstate` in this folder and is never committed.

**Rationale:**
- One person applies and destroys this project in one sitting.
- A remote backend needs resources of its own, which would have to exist before this project and outlive it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs, which protects one machine and not a team ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| No extra resources to clean up | State holds the bucket's attributes and the policy document in plain text. It must be kept out of git and backed up somewhere private |

**Production mitigations:**
1. A remote backend with locking and encryption at rest.
2. State access limited to the people and pipelines that run Terraform.

---

## 11. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file is committed and holds the exact provider version, 5.100.0.

**Rationale:**
- The dependency lock file records the provider version that was selected, with checksums, so that the next `terraform init` makes the same selection ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)).
- `~> 5.0` holds the provider to major version 5 ([Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions)), so an upgrade to a new major version is a decision and not an accident.
- Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | Moving to a newer provider is a deliberate step: `terraform init -upgrade`, then a review of the plan |
| A clear floor for the Terraform version | The AWS provider is held to major version 5 |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.

---

## 12. What This Baseline Leaves Out

**Decision:** `main.tf` declares no CloudFront distribution, certificate or DNS record, no object, no `force_destroy` on the bucket, no versioning and no access logging.

**Rationale:**
- The project is the bucket as a website and its permissions. HTTPS and a custom domain need CloudFront in front of the bucket, since Amazon S3 static websites support only HTTP endpoints ([Tutorial: Configuring a static website on Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/HostingWebsiteOnS3Setup.html)). That is a project of its own.
- The content is not part of the infrastructure: the code creates an empty site, and pages are uploaded apart from it.
- A bucket can be deleted only when it is empty ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). Without `force_destroy`, a destroy of a bucket that still holds content stops with an error. That stop is wanted here: the code never removes content that somebody put there.
- In deployment-01 two test objects were uploaded after the apply (evidence section 1, block FIXTURE). Before the destroy exactly those two keys were deleted and the whole bucket was read again and found empty; then the destroy removed the four resources (evidence section 4, block DESTROY).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Four resources that can be read in one sitting | The site is HTTP only and has no domain of its own |
| A destroy cannot delete content by itself | The bucket must be emptied by hand or by a script before a destroy |

**Recommended next step:** Before the site serves real visitors, put CloudFront with origin access control in front of the bucket, turn decisions 3 and 4 back to true, replace the statement of decision 2 by one for the distribution, and switch on access logging.
