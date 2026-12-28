# Interview Questions: S3 Static Site

DevOps-level interview questions on Amazon S3 static website hosting, public access and bucket policies, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/s3-static-site-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational S3 Concepts

**Q1. What is a general purpose bucket, and why can this project's bucket name not have a default?**

A bucket is the container for objects in Amazon S3, and a general purpose bucket lives in a global namespace: its name must be unique across all AWS accounts in all Regions of a partition ([General purpose buckets overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/UsingBucket.html), [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)). A name written into public code could be created by one reader only. So `variables.tf` declares `bucket_name` with no default, and the caller gives the name (`docs/design-decisions.md`, decision 8).

---

**Q2. What does static website hosting add to a bucket?**

A second way to reach it. With website hosting on, the bucket has a website endpoint beside its REST API endpoint. A request for the root of the site returns the index document, and an error returns an HTML document ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). In `main.tf` this is the resource `aws_s3_bucket_website_configuration.static_site`, with the index document `index.html` and the error document `error.html`. The deployment read the configuration back with those two names (evidence section 2, block I1).

---

**Q3. How do the website endpoint and the REST API endpoint differ?**

They serve different callers. The website endpoint is for browsers: public content, GET and HEAD only, HTTP only. The REST API endpoint is for programs with credentials and takes every operation ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). The checks of this project use both on purpose: the two reads go to the website endpoint, and the two refusals to the REST API endpoint, so that a refusal comes from the bucket's permissions (`docs/setup-guide.md`, step 9).

| | Website endpoint | REST API endpoint |
|---|---|---|
| Content | Only publicly readable content | Public and private content |
| Requests | GET and HEAD on objects | All bucket and object operations |
| A request for the root | The index document | A list of the object keys |
| An error | An HTML document | An XML error response |
| SSL | Not supported | Supported |
| Evidence in this project | Section 3, blocks B1 and B2 | Section 3, blocks B3 and B4 |

---

**Q4. What does the website endpoint of this bucket look like, and where does the address come from?**

It is built from the bucket name and the Region. AWS gives two forms, one with a dash and one with a dot before the Region ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). Nobody builds it by hand here: `outputs.tf` returns the attribute `website_endpoint` of the website configuration. The deployment's output shows the dash form for `us-east-1`, without a scheme (evidence section 1, block OUTPUTS), which is why the setup guide puts `http://` in front of it (`docs/setup-guide.md`, step 9).

---

**Q5. What does this project cost while it exists?**

A bucket is charged for storage and for requests ([Amazon S3 pricing](https://aws.amazon.com/s3/pricing/)). With two test objects of 71 bytes (evidence section 1, block FIXTURE) the amount is negligible; the rates and their source are in `docs/setup-guide.md`, step 11. The point an interviewer wants is the second one: in general the bucket owner is billed for requests answered with 200 or with a 4XX error, and for a website bucket also when the custom error document is returned ([Billing for Amazon S3 error responses](https://docs.aws.amazon.com/AmazonS3/latest/userguide/ErrorCodeBilling.html)). This bucket answers anyone's reads, so a stranger's reads and 404s go on the owner's bill. The same page sets a limit: a request refused with `AccessDenied` (403) that comes from outside the owner's account or organization is not charged, so a stranger's refused writes and listings, the kind of request blocks B3 and B4 of evidence section 3 show, are not. That is a reason to destroy it in the same sitting.

---

## Static Website Hosting

**Q6. What is an index document, and what happened at the root of this site?**

The index document is the page Amazon S3 returns when a request goes to the root of the site or to a folder, and not to a specific page ([Configuring an index document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/IndexDocumentSupport.html)). The name in the configuration and the name of the uploaded file must match exactly; it is case sensitive. In deployment-01 an anonymous GET of `/` returned status 200 and a body equal to the uploaded `index.html`, byte for byte (evidence section 3, block B1).

**A Request for the Root of the Site**

```mermaid
flowchart LR
    V[Visitor, no credentials] -->|GET / over HTTP| W[Website endpoint]
    W --> C{Website configuration}
    C -->|root or folder| I[index.html]
    C -->|4XX error| E[error.html]
    I --> P{Bucket policy allows s3:GetObject to everyone}
    E --> P
    P -->|yes| R[The object is returned]
```

---

**Q7. What is the error document, and which status did a missing page return here?**

The error document is a custom HTML page that Amazon S3 returns for errors of the 4XX class ([Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html)). In deployment-01 a GET of a key the bucket did not hold returned status 404 and a body equal to the uploaded `error.html` (evidence section 3, block B2). So the visitor saw the site's own page, and the status still said that the page does not exist.

---

**Q8. Before the deployment, could you say whether a missing key would give 403 or 404?**

Not from the pages alone, and that is worth saying in an interview. The page on error documents lists 404 for a key that does not exist at the website endpoint ([Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html)). The API page for reading an object describes 403 when the object does not exist and the caller has no `s3:ListBucket` permission ([GetObject](https://docs.aws.amazon.com/AmazonS3/latest/API/API_GetObject.html)), and the policy of this project gives the public no such permission (`main.tf`). The check was therefore written to accept either status and to record which one came. It was 404 (evidence section 3, block B2).

---

**Q9. Why is the site empty right after `terraform apply`?**

Because the code declares infrastructure and no content. `main.tf` has no object resource (`docs/design-decisions.md`, decision 12). A request for the root would find no index document, which is one of the documented causes of a 404 at a website endpoint ([Configuring a custom error document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/CustomErrorDocSupport.html)). The deployment uploaded two small test pages after the apply and listed the bucket to show that it held exactly those two (evidence section 1, block FIXTURE). They were removed again before the destroy (evidence section 4, block DESTROY).

---

**Q10. Can this site be reached over HTTPS?**

No. Amazon S3 website endpoints do not support HTTPS ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). The checks B1 and B2 name the scheme `http` in their request lines (evidence section 3, blocks B1 and B2). The same page names Amazon CloudFront in front of the bucket as the way to serve such a site over HTTPS. This project leaves that out on purpose and says so (`docs/design-decisions.md`, decision 12).

---

**Q11. What happens with folders, and with an address that has no trailing slash?**

A bucket is flat, and a key such as `photos/index.html` only looks like a folder. For a request that ends in a slash, Amazon S3 returns the index document of that level. Without the slash it first looks for an object of that name, and if there is none but an index document exists below it, it answers with a 302 redirect to the address with the slash ([Configuring an index document](https://docs.aws.amazon.com/AmazonS3/latest/userguide/IndexDocumentSupport.html)). This project's fixture has no folders: its two keys are at the root (evidence section 1, block FIXTURE).

---

## Public Access and the Bucket Policy

**Q12. What exactly makes this bucket public?**

Three things together, and the design decisions name each one. A bucket policy with one statement allows `s3:GetObject` to the principal `*` on every object (`docs/design-decisions.md`, decision 2). Two settings of the public access block are off so that this policy can be stored and can take effect (decisions 3 and 4). All three are in `main.tf`. The deployment read back the statement (evidence section 2, block I2) and the settings (evidence section 2, block I3), and Amazon S3 itself reported the policy status as public (evidence section 2, block I4).

---

**Q13. What do the four Block Public Access settings do, and how does this project set them?**

Two are about ACLs and two about policies ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). The project keeps the ACL pair on and turns the policy pair off, each in a line of `main.tf`.

| Setting | When it is on | In this project | Evidence |
|---|---|---|---|
| `BlockPublicAcls` | Requests that carry a public ACL fail | true | Section 2, block I3 |
| `IgnorePublicAcls` | Public ACLs on the bucket and its objects are ignored | true | Section 2, block I3 |
| `BlockPublicPolicy` | A bucket policy that allows public access is rejected | false | Section 2, block I3 |
| `RestrictPublicBuckets` | A bucket with a public policy is limited to AWS service principals and authorized users of the account | false | Section 2, block I3 |

---

**Q14. The AWS walkthrough for a website turns all four settings off. Why does this project turn off only two?**

Because the site is opened by a policy and uses no ACL. The two ACL settings do nothing for a policy, so leaving them on costs nothing and means a public ACL set by mistake has no effect (`docs/design-decisions.md`, decision 5). The walkthrough does turn all four off ([Setting permissions for website access](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteAccessPermissionsReqd.html)). The deployment showed that the site is served with the two on: the settings read back as two true and two false (evidence section 2, block I3), and the anonymous read of the index page succeeded (evidence section 3, block B1).

**The One Way In for the Public**

```mermaid
flowchart TD
    A[Anonymous request] --> B{Through an ACL?}
    B -->|yes| X[Ignored: IgnorePublicAcls is true]
    B -->|no| C{Bucket policy statement}
    C -->|s3:GetObject on an object| Y[Allowed]
    C -->|any other action| Z[Denied: no statement allows it]
```

---

**Q15. Block Public Access exists for the bucket and for the account. Which one wins?**

The stricter one. Amazon S3 applies the most restrictive combination of the settings of the bucket and of the account ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). This code sets the bucket's settings only. In an account whose own `BlockPublicPolicy` is on, the apply of the policy would be rejected whatever `main.tf` says, and with `RestrictPublicBuckets` on, visitors would be refused. Both cases are in section 4 of `docs/troubleshooting.md`.

---

**Q16. How does Amazon S3 decide that a bucket policy is public?**

It starts from the assumption that the policy is public and then looks for what would make it not public: access granted only to fixed values, such as a named AWS principal, a fixed address range or fixed values of certain condition keys ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). The statement in `main.tf` has the principal `*` and no condition, so nothing narrows it. The deployment asked Amazon S3 directly, and the answer was `true` (evidence section 2, block I4).

---

**Q17. Visitors can read. How do you know they cannot write or list?**

By asking as a visitor. The policy allows one action, `s3:GetObject`, which AWS advises for a website so that visitors can neither list the bucket nor add content ([Access control in Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-management.html)). Reading the policy is not proof, so the deployment sent two requests with no credentials to the REST API endpoint: a PUT of an object and a GET of the bucket's root, which is a listing. Each came back with status 403 and the error code `AccessDenied` (evidence section 3, blocks B3 and B4). `AccessDenied` is the documented code for a 403 ([Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)).

---

**Q18. The policy's resource is an ARN. Why does it show no account ID, and why is it written by hand?**

The ARN of an object is built from the partition, the bucket name and the key, and holds no account number and no Region ([Actions, resources, and condition keys for Amazon S3](https://docs.aws.amazon.com/service-authorization/latest/reference/list_amazons3.html)). `main.tf` writes it from the variable `bucket_name` and not from the bucket resource's `arn` attribute, so that every value of the policy is known when the plan is made (`docs/design-decisions.md`, decision 7). The policy read back from AWS carries the resource in that form (evidence section 2, block I2).

---

## Terraform Patterns

**Q19. How is the configuration split across files?**

By purpose, with one file per kind of declaration (`docs/architecture.md`, Terraform File Responsibilities).

| File | Holds |
|---|---|
| `main.tf` | The bucket and its three settings |
| `variables.tf` | Three variables, one of them required |
| `outputs.tf` | The bucket name and the website endpoint |
| `provider.tf` | The provider, its region and the default tags |
| `versions.tf` | The Terraform and provider constraints |

---

**Q20. In what order does Terraform create the four resources, and where does it need help?**

The three settings each take their `bucket` argument from the bucket's `id` in `main.tf`, so Terraform sees that the bucket comes first. It cannot see that the policy must wait for the public access block, because the policy uses no attribute of it. `depends_on` is the meta-argument for a dependency Terraform cannot infer ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)), and the policy declares it (`docs/design-decisions.md`, decision 6).

**Dependencies in `main.tf`**

```mermaid
flowchart TD
    B[aws_s3_bucket.static_site] --> W[aws_s3_bucket_website_configuration.static_site]
    B --> A[aws_s3_bucket_public_access_block.static_site]
    B --> P[aws_s3_bucket_policy.static_site]
    A -->|depends_on| P
```

---

**Q21. What would go wrong without that `depends_on`?**

Terraform would see no dependency between the policy and the public access block, so nothing would make it finish the one before it works on the other; that is what `depends_on` adds ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)). If the policy arrived while `BlockPublicPolicy` was still on, Amazon S3 would reject it, since that setting rejects a bucket policy that allows public access ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)), and all four settings are on for a new bucket by default ([Getting started with Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/GetStartedWithS3.html)). In deployment-01 the apply created all four resources without an error (evidence section 1, block APPLY). The evidence does not record the order, so the order rests on the code and on the linked pages.

---

**Q22. `bucket_name` has no default. What does Terraform do when no value is given?**

It asks. When a variable has no default and no value is given, Terraform prompts for one before it generates a plan ([Use input variables to add module arguments](https://developer.hashicorp.com/terraform/language/values/variables)). In automation the prompt is turned off with `-input=false` ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)), and then the value has to come from the command line, a variable file or the environment. The destroy of deployment-01 shows the name passed with `-var` (evidence section 4, block DESTROY).

---

**Q23. The apply command of the deployment has no `-var`. Why did it not need the bucket name?**

Because it applied a saved plan. A plan saved with `-out` holds the plan options, the input variables among them, and can be passed to `terraform apply` later ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)). The name was given once, when the plan was made. The evidence shows the apply command with the plan file and no variable (evidence section 1, block APPLY). The destroy is different: `terraform destroy` does not accept a plan file and plans for itself ([terraform destroy command](https://developer.hashicorp.com/terraform/cli/commands/destroy)), so it was given the name again (evidence section 4, block DESTROY).

**One Reviewed Plan, Applied as It Is**

```mermaid
flowchart LR
    A[terraform plan with -var and -out] --> B[Plan file: 4 to add, with the bucket name]
    B --> C[Review: the public statement and the four settings]
    C --> D[terraform apply of the plan file, no -var]
    D --> E[Checks, then the two objects removed]
    E --> F[terraform destroy with -var]
```

---

**Q24. Why is a saved plan treated like a secret here?**

Because of what it holds. The plan file contains the full configuration, the values of the planned changes and the plan options, and sensitive data is stored in it in clear text even where the terminal hides it ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)). This project's plan holds nothing secret, only a bucket name and a public policy, but the habit is the point: the repository ignores `*.tfplan`, and the plan file is never committed (`docs/setup-guide.md`, step 5).

---

**Q25. What do `versions.tf` and the lock file each do?**

`versions.tf` sets the limits: Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file records the provider version that was selected, with checksums, so that the next `terraform init` makes the same selection ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). The constraint says what is allowed, the lock file says what is used (`docs/design-decisions.md`, decision 11). Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

---

**Q26. How are tags applied, and what did the deployed bucket carry?**

Three tags come from `default_tags` in `provider.tf`: `Project`, `Tier` and `ManagedBy`. The bucket adds its own `Name` in `main.tf`. A tag set on a resource overrides a default tag of the same name ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)). The bucket carried exactly those four (evidence section 2, block I5). The other three resources have no `tags` argument in `main.tf`, which matters for the cleanup: a search by tag finds the bucket and nothing else (`docs/design-decisions.md`, decision 9).

---

## Security

**Q27. What are the risks of a public bucket, and how does this project limit them?**

Anyone who knows or guesses a key can read that object, so nothing private may ever be stored there, and the owner pays for the reads of strangers, their 404s included; requests refused with `AccessDenied` (403) from outside the owner's account or organization are not charged ([Billing for Amazon S3 error responses](https://docs.aws.amazon.com/AmazonS3/latest/userguide/ErrorCodeBilling.html)). The project limits the exposure in four ways: the policy allows reading objects and nothing else (`docs/design-decisions.md`, decision 2); the two ACL settings stay on, so the policy is the only way in (decision 5); the test objects hold one line of plain text each (evidence section 1, block FIXTURE); and the bucket was destroyed in the same sitting (evidence section 4, blocks DESTROY and CLEANUP).

---

**Q28. Is the content encrypted, at rest and in transit?**

At rest, yes, without any line of code. Amazon S3 applies server-side encryption with S3 managed keys as the base level of encryption for every bucket, and all new objects are encrypted automatically ([Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html)). Each upload of the deployment answered `AES256` (evidence section 1, block FIXTURE). In transit, no: the website endpoint is HTTP only ([Website endpoints](https://docs.aws.amazon.com/AmazonS3/latest/userguide/WebsiteEndpoints.html)). For public pages encryption at rest protects little, since the policy hands the content to anyone; the gap that matters is the missing HTTPS (`docs/design-decisions.md`, decision 12).

---

**Q29. How would you serve the same site without a public bucket?**

Keep the bucket private and put Amazon CloudFront in front of it with origin access control. AWS names this as the way to host a static website with all four Block Public Access settings on ([Tutorial: Configuring a static website on Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/HostingWebsiteOnS3Setup.html)). In this code that means: the two policy settings go back to true, the statement for everyone is replaced by one for the distribution, and the `depends_on` goes with it (`docs/design-decisions.md`, decisions 2, 3, 4 and 6).

**Today and the Production Shape**

```mermaid
flowchart LR
    subgraph Today
        V1[Visitor] -->|HTTP| W[S3 website endpoint] --> B1[Public bucket]
    end
    subgraph Production
        V2[Visitor] -->|HTTPS| CF[CloudFront distribution] -->|origin access control| B2[Private bucket]
    end
```

---

**Q30. How do you keep sensitive values out of a public repository in a project like this?**

By never writing them down. The state file holds the bucket's attributes and the policy in plain text and stays out of git, as do saved plans and variable files (`docs/architecture.md`, State Management). The evidence file masks the account ID as a placeholder, and this deployment's output held none to mask, because the ARN of a bucket carries no account number (evidence section 2, block I2). The bucket name is shown on purpose: it is public the moment the site is (`docs/setup-guide.md`, the introduction).

---

## Production Readiness

**Q31. This project keeps state locally. Why, and what is the production answer?**

Locally because one person applies and destroys it in one sitting, and a remote backend needs resources that must exist first (`docs/design-decisions.md`, decision 10). The local backend locks the state with system APIs, which protects one machine and not a team ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)). For shared use the answer is a remote backend with locking and encryption at rest, and access to the state limited to the people and pipelines that run Terraform.

---

**Q32. How would you run this for dev, staging and production?**

One configuration, one state per environment, and a bucket name built from a prefix and the environment, so that the caller passes one short value (`docs/design-decisions.md`, decision 8). The value of the `Project` tag is already a variable, `project_name` in `variables.tf`. The names must still be unique across all accounts ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)), so a prefix that belongs to the organization is part of the design, not a detail.

---

**Q33. What would you add before real visitors use the site?**

In the order of `docs/design-decisions.md`, decision 12: CloudFront with origin access control in front of a private bucket, which also brings HTTPS and a custom domain; the two policy settings of the public access block back to true; and access logging. Versioning is a further option, at the price that all object versions must be deleted before the bucket can be ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). None of these is in `main.tf` today.

---

## DevOps and Platform Engineering

**Q34. "The apply succeeded" and "it works" are different claims. How did you separate them here?**

By three kinds of evidence. The apply shows that four resources were created (evidence section 1, block APPLY). The inspections show that each is configured as the code says: the website configuration, the policy, the four settings, the public status and the tags (evidence section 2, blocks I1 to I5). The behavior checks show what a visitor meets: two reads that succeed and two attempts that are refused (evidence section 3, blocks B1 to B4). Only the third kind answers "does it work", and only its second half answers "is it safe enough".

| Claim | Proven by | Evidence |
|---|---|---|
| It was created | The apply summary and the state list | Section 1, block APPLY |
| It is configured as written | Five reads of the bucket's settings | Section 2, blocks I1 to I5 |
| Visitors can read the site | Two anonymous reads | Section 3, blocks B1 and B2 |
| Visitors can do nothing else | Two anonymous attempts, refused | Section 3, blocks B3 and B4 |

---

**Q35. The destroy of a bucket fails when it holds objects. How did this project handle that?**

A bucket can be deleted only when it is empty ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)), and `main.tf` sets no `force_destroy`, so Terraform never removes content by itself (`docs/design-decisions.md`, decision 12). In deployment-01 the versioning status was read first, exactly the two test keys were deleted, the whole bucket was read again and found empty, with no version and no delete marker, and only then did the destroy remove the four resources (evidence section 4, block DESTROY). Deleting two named keys and stopping on anything else is slower than emptying a bucket, and it cannot delete something nobody meant to delete.

---

**Q36. How do you know the destroy really removed everything?**

Not from the destroy's own summary. After it, the state was read back and listed no resource, and the list of addresses before the destroy equalled the list after the apply (evidence section 4, block DESTROY). Then the account was asked directly: the bucket was absent, and no bucket of the account carried the project's tag (evidence section 4, block CLEANUP). The last point of a bucket's cleanup is not technical: the name is free again, and another account can create it and receive requests meant for the old one ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)).

---

**Q37. How would you put a change to this site's infrastructure into a pipeline?**

Plan and apply as two steps with a review between them. The pipeline runs `terraform init -lockfile=readonly` and `terraform plan` with `-input=false`, the bucket name and `-out`, and a person reviews the saved plan: for this project that means the policy statement and the four settings, since they decide who can read the bucket. The apply step then runs that plan file and nothing else ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)). After the apply the same checks as in `docs/setup-guide.md`, steps 8 and 9, run as a gate, the two refusals included.
