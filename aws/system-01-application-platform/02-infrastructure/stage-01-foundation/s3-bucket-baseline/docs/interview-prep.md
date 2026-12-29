# Interview Questions: S3 Bucket Baseline

DevOps-level interview questions on Amazon S3 versioning, public access and default encryption, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/s3-bucket-baseline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational S3 Concepts

**Q1. What is a general purpose bucket, and what does this project create?**

A bucket is the container for objects in Amazon S3. This project creates one general purpose bucket and two settings on it: versioning and the public access block, each a resource block of its own in `main.tf`. It creates no object. The deployment listed exactly these three addresses in the state (evidence section 1, block APPLY).

---

**Q2. What are the rules for a bucket name?**

A name is 3 to 63 characters long, holds only lowercase letters, numbers, periods and hyphens, and begins and ends with a letter or a number. It must be unique across all AWS accounts in all Regions of a partition, and it cannot be changed after the bucket is created ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)). This project takes the name from the variable `bucket_name`, whose default follows those rules (`docs/design-decisions.md`, decision 5).

---

**Q3. A bucket name is unique in a partition. What does that mean for this code?**

That the default in `variables.tf` can be in use only once, by whoever creates it first. A reader has to pass a name with `-var`. It also means a name is not reserved: after a destroy, another account can create a bucket of the old name and receive requests meant for the deleted one ([Deleting a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/delete-bucket.html)). AWS therefore recommends to empty the bucket and keep it where the name matters ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)).

---

**Q4. What does a new bucket have without any setting in the code?**

Three things that matter here. It allows no public access by default ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). Its new objects are encrypted with SSE-S3 ([Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html)). And it is unversioned ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). The first two protect the content from others; the third means that an overwrite or a delete is final. That is why the code spends a resource on versioning and none on encryption (`docs/design-decisions.md`, decisions 1 and 3).

| Setting | Without any code | In this project | Evidence |
|---|---|---|---|
| Versioning | Unversioned | `Enabled`, declared | Section 2, block I3 |
| Public access block | No public access by default, and users can change that | All four settings on, declared | Section 2, block I2 |
| Encryption of new objects | SSE-S3 | SSE-S3, not declared | Section 2, block I4 |
| Bucket policy | None | None | Section 2, block I6 |

---

**Q5. What does this project cost while it exists?**

An empty bucket stores nothing, so what remains is requests. The rates the deployment was planned with, and their source, are in `docs/setup-guide.md`, step 10. The point an interviewer wants is another one: with versioning on, each version is stored and charged as a whole object, so three versions of an object are charged as three objects ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). The size a plain listing shows is then not the size on the bill.

---

## Versioning

**Q6. Which states can a bucket be in, and can versioning be turned off?**

Three: unversioned, which is the default, versioning-enabled and versioning-suspended. Once enabled, a bucket never returns to unversioned; it can only be suspended ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). Terraform follows that: destroying the `aws_s3_bucket_versioning` resource suspends versioning on the bucket ([aws_s3_bucket_versioning](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket_versioning)). So enabling it is a one-way decision for the life of a bucket (`docs/design-decisions.md`, decision 1).

**The States of a Bucket**

```mermaid
flowchart LR
    U[Unversioned, the default] -->|enable| E[Versioning-enabled]
    E -->|suspend| S[Versioning-suspended]
    S -->|enable| E
```

---

**Q7. What happens when an object is overwritten in this bucket?**

The upload becomes a new version with its own version ID, and the old version stays ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). In deployment-01 the same key was uploaded twice. A plain read then gave the second file, 75 bytes, and a read with the first version ID still gave the first file, 74 bytes, each equal to its file byte for byte (evidence section 3, block B2).

---

**Q8. What does a delete do, and what is a delete marker?**

It depends on whether the request names a version. A delete with only the key creates a delete marker over the current version, and the object disappears from the bucket while its versions stay. A delete with a version ID deletes that version ([Deleting Amazon S3 objects](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjects.html)). In deployment-01 the delete without an ID answered `true` for the delete marker, and the next read was refused with `NoSuchKey` (evidence section 3, block B3).

**Two Kinds of Delete**

```mermaid
flowchart TD
    D[Delete request] --> Q{Names a version ID?}
    Q -->|no| M[Delete marker becomes the current version]
    M --> K[Read answers NoSuchKey, all versions kept]
    Q -->|ID of a version| P[That version is gone for good]
    Q -->|ID of a delete marker| B[The object reappears]
```

---

**Q9. A colleague deleted an object by mistake. How do you bring it back?**

Find the delete marker and delete it by its own version ID; the object then reappears ([Deleting Amazon S3 objects](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjects.html)). Deployment-01 did exactly this: the marker's version ID was given to a second delete, and the plain read that follows returned the second file again, byte for byte (evidence section 3, block B3). The commands are in section 4 of `docs/troubleshooting.md`. If the colleague deleted a version by its ID, nothing brings it back ([Deleting object versions from a versioning-enabled bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjectVersions.html)).

---

**Q10. Why did the deployment wait 15 minutes before it wrote the first object?**

Because AWS recommends it. After versioning is enabled on a bucket for the first time, the change can take up to 15 minutes to reach all of Amazon S3, and reads of new objects may answer 404 `NoSuchKey` in that time ([Enabling versioning on buckets](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)). A check that fails for that reason would look like a fault of the bucket. The inspections do not write, so they do not have to wait (`docs/setup-guide.md`, steps 7 and 8). The provider's page draws the same conclusion for code: do not enable versioning and create an important object in one configuration ([aws_s3_bucket_versioning](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket_versioning)).

---

**Q11. What happens to objects that were in a bucket before versioning was enabled?**

They do not change. They have the version ID `null`, and from the next change on they get versions like any other object ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). In this project the question does not arise, because `main.tf` declares versioning together with the bucket and no object is written before both exist.

---

**Q12. Versions pile up. What do you do about it?**

Add a lifecycle rule. `NoncurrentVersionExpiration` permanently removes versions that are no longer current, and what it removes cannot be recovered ([Deleting object versions from a versioning-enabled bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjectVersions.html)). So the number of days is a decision about how far back a mistake can be undone. This project has no such rule, on purpose and with its cost named (`docs/design-decisions.md`, decision 11); an example is in section 4 of `docs/troubleshooting.md`.

---

**Q13. Is versioning a backup?**

No. It protects against an overwrite and a simple delete in the same bucket, and both were shown to be undone (evidence section 3, blocks B2 and B3). It does not protect against somebody who may delete versions by their ID, which is permanent ([Deleting object versions from a versioning-enabled bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DeletingObjectVersions.html)), nor against the loss of the bucket. AWS names S3 Object Lock against deletion and replication for a copy in another Region, and replication needs versioning on both buckets ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)). Versioning is the ground those two stand on.

---

## Public Access and Encryption

**Q14. What do the four Block Public Access settings do?**

Two are about access control lists and two about policies ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). This project turns all four on in `main.tf`.

| Setting | When it is on | Evidence |
|---|---|---|
| `BlockPublicAcls` | Calls that set a public ACL fail | Section 2, block I2 |
| `IgnorePublicAcls` | Public ACLs that exist are ignored | Section 2, block I2 |
| `BlockPublicPolicy` | A bucket policy that allows public access is rejected | Section 2, block I2 |
| `RestrictPublicBuckets` | A bucket with a public policy is open only to AWS service principals and authorized users of the owner's account | Section 2, block I2 |

---

**Q15. A new bucket is private by default. Why set the four settings at all?**

Because the default says how a bucket starts, not how it stays. AWS adds in the same place that users can modify policies or permissions to allow public access ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). The settings turn "nobody has opened it" into "it cannot be opened without changing this first". There is a second reason in the code: each argument of the Terraform resource defaults to `false` when it is left out ([aws_s3_bucket_public_access_block](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket_public_access_block)), so all four are written out (`docs/design-decisions.md`, decision 2).

---

**Q16. The settings exist for the bucket and for the account. Which one wins?**

The stricter one. Amazon S3 applies the most restrictive combination of the settings of the access point, the bucket and the account ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). This code sets the bucket's settings only. AWS recommends all four for the account as well, which is the first mitigation of decision 2 in `docs/design-decisions.md`.

---

**Q17. The anonymous read answered 403. What exactly does that prove?**

That a stranger could not read an object that was there. The check read the object with credentials first, through the AWS CLI, and asked for the same object by a plain HTTPS request without credentials directly after it: status 403, error code `AccessDenied` (evidence section 3, block B4). It does not prove which setting refused it. The bucket has no policy that would allow the read (evidence section 2, block I6), and the public access block is on as well (evidence section 2, block I2). Saying what a test does not prove is part of the answer.

**What Check B4 Compares**

```mermaid
flowchart LR
    O[One object, one key] --> A[Read with credentials]
    O --> B[Read with no credentials]
    A --> R1[75 bytes returned]
    B --> R2[403 AccessDenied]
```

---

**Q18. Is the content encrypted, although the code says nothing about it?**

Yes. Amazon S3 applies SSE-S3 as the base level of encryption to every bucket and encrypts all new objects ([Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html)). The deployment did not take that on trust: the bucket's default read back as `AES256` (evidence section 2, block I4), and each upload answered `AES256` (evidence section 3, blocks B1 and B2). Leaving the block out of `main.tf` is decision 3 of `docs/design-decisions.md`.

---

**Q19. SSE-S3, SSE-KMS or SSE-C: how do you choose?**

By who has to control the key. SSE-S3 is the default and needs nothing. SSE-KMS gives control over key rotation and access grants, at the price of AWS KMS charges and request quotas ([Configuring default encryption](https://docs.aws.amazon.com/AmazonS3/latest/userguide/default-bucket-encryption.html)). SSE-C brings the key with each request, and new general purpose buckets reject it unless it is enabled on purpose ([Blocking or unblocking SSE-C for a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/blocking-unblocking-s3-c-encryption-gpb.html)).

| | SSE-S3 | SSE-KMS | SSE-C |
|---|---|---|---|
| Key managed by | Amazon S3 | You, in AWS KMS | You, per request |
| Can be the bucket's default | Yes | Yes | No |
| On a new bucket | On | Has to be set | Blocked |
| In this project | Yes, by default | No | Blocked (evidence section 2, block I4) |

---

**Q20. Why does the project not use ACLs?**

Because they are off. ACLs are disabled for new buckets by default ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)), and a request that sets one then fails with status 400 and `AccessControlListNotSupported` ([Object Ownership: Troubleshooting](https://docs.aws.amazon.com/AmazonS3/latest/userguide/object-ownership-error-responses.html)). `main.tf` declares nothing that would turn them on. The two ACL settings of the public access block stay on all the same: they cost nothing and would matter if somebody enabled ACLs later (`docs/design-decisions.md`, decision 2).

---

## Terraform Patterns

**Q21. Why are versioning and the public access block separate resources?**

Because the inline form is on its way out. The `versioning` argument of `aws_s3_bucket` is deprecated, and the provider names `aws_s3_bucket_versioning` in its place ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)). The split also shows in a plan: a change of versioning appears under its own address and not inside a change of the bucket (`docs/design-decisions.md`, decision 6).

---

**Q22. How does Terraform know the order of the three resources?**

From the references. Both settings take their `bucket` argument from the bucket's `id` in `main.tf`, so the bucket comes first. HashiCorp recommends such expression references over `depends_on` where they are possible ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)). The two settings do not refer to each other, so nothing orders them.

**Dependencies in `main.tf`**

```mermaid
flowchart TD
    B[aws_s3_bucket.platform_baseline_bucket] --> V[aws_s3_bucket_versioning.platform_baseline_bucket]
    B --> P[aws_s3_bucket_public_access_block.platform_baseline_bucket]
```

---

**Q23. How are tags applied, and what did the deployed bucket carry?**

Three tags come from `default_tags` in `provider.tf`: `Project`, `Tier` and `ManagedBy`. The bucket adds its own `Name` in `main.tf`. A tag on the resource overwrites a default tag with the same key ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)). The bucket carried exactly those four (evidence section 2, block I5). The two settings have no `tags` argument in `main.tf`, so a search by tag finds the bucket and nothing else (`docs/design-decisions.md`, decision 8).

---

**Q24. The apply command of the deployment has no `-var`. Why does yours need one only at the plan?**

The deployment used the default name, so it needed none (evidence section 1, block APPLY). With another name, the name is given when the plan is made. A saved plan holds the final result of the planning options, and no further planning options can be given with it ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). `terraform destroy` is different: it accepts no plan file ([terraform destroy](https://developer.hashicorp.com/terraform/cli/commands/destroy)), so the name is given to it again (`docs/setup-guide.md`, steps 5, 6 and 10).

**One Reviewed Plan, Applied as It Is**

```mermaid
flowchart LR
    A[terraform plan with -var and -out] --> B[Plan file: 3 to add]
    B --> C[Review: status Enabled, four settings true, no policy]
    C --> D[terraform apply of the plan file]
    D --> E[Checks, then every version removed]
    E --> F[terraform destroy with -var]
```

---

**Q25. What do `versions.tf` and the lock file each do?**

`versions.tf` sets the limits: Terraform `>= 1.5.0` and the AWS provider `~> 5.0`, which lets only the last named part of the version increase ([Version constraints](https://developer.hashicorp.com/terraform/language/expressions/version-constraints)). The lock file records the version that was selected, so that Terraform makes the same decision again ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). The constraint says what is allowed, the lock file says what is used (`docs/design-decisions.md`, decision 10). Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

---

**Q26. What does Terraform keep in state, and what if this state were lost?**

The mapping between the addresses in the code and the real resources ([Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose)). Without it, Terraform no longer knows that the bucket is its own. The error code of a new apply does not say reliably whose bucket is in the way: `BucketAlreadyOwnedByYou` is not returned in US East (N. Virginia) ([Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html)), so list the account's buckets first. The way back is an `import` block for the bucket, shown in section 3 of `docs/troubleshooting.md`.

---

**Q27. What is drift, and which drift would Terraform see in this project?**

Drift is a difference between the real resource and the code that comes from a change outside Terraform, for example in the console. A plan first reads the current state of the existing objects and then compares it with the configuration; with `-refresh=false` such changes are ignored ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). What it can compare is what the code declares.

| Change made by hand | Seen by a plan? | Why |
|---|---|---|
| Versioning suspended | Yes | The status is declared in `main.tf` |
| One of the four public access settings turned off | Yes | All four are declared in `main.tf` |
| A tag of the bucket changed | Yes | The four tags are declared in `main.tf` and `provider.tf` |
| Default encryption changed, or a bucket policy added | No | Neither is configured, and the provider detects drift there only where a value is configured ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)) |

The last row is the price of decisions 3 and 4 in `docs/design-decisions.md`. A check outside Terraform has to cover it, such as the reads of `docs/setup-guide.md`, step 7. Deployment-01 made no change by hand, so this answer rests on the code and the linked pages and not on evidence.

---

## Security

**Q28. Who can read this bucket?**

By this design nobody outside the account, and inside it whoever IAM allows. The bucket has no policy (evidence section 2, block I6), all four public access settings are on (evidence section 2, block I2), and an anonymous read was refused (evidence section 3, block B4). AWS advises to grant only the permissions a task needs ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)); in this design that work is done in IAM and not in this code (`docs/design-decisions.md`, decision 4).

---

**Q29. How does a bucket policy differ from an IAM policy, and can another account still get access with all four settings on?**

By what each is attached to. An identity-based policy is attached to a user, a group or a role and says what that identity may do. A bucket policy is resource-based: it is attached to the bucket and says who may do what with it ([Identity-based policies and resource-based policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_identity-vs-resource.html)).

| | Within one account | From another account |
|---|---|---|
| What is needed | One Allow, in either policy | An Allow in both: the identity's policy there and the bucket policy here |
| A Deny in either | Wins | Wins |

So this bucket needs no policy for its own account, and has none (`docs/design-decisions.md`, decision 4). For another account it would need one, and the four settings do not stand in the way: they act on public policies, and a policy that grants access only to fixed values, such as a named principal, is not public ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)). With `Principal` set to `*` and no such limit it is public, and `block_public_policy` rejects it. One public statement makes the whole policy public: if such a policy is already in place, `restrict_public_buckets` also cuts off the other account that a second statement names ([Blocking public access to your Amazon S3 storage](https://docs.aws.amazon.com/AmazonS3/latest/userguide/access-control-block-public-access.html)).

---

**Q30. How would you force every client to use HTTPS?**

With a bucket policy that denies requests without TLS, using the condition key `aws:SecureTransport`. AWS recommends this ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)). The policy only denies, so it opens nothing, and the public access block can stay as it is. It is the recommended next step of decision 4 in `docs/design-decisions.md`; `main.tf` does not have it today.

---

**Q31. Why is a saved plan, and the state, treated as sensitive?**

Because of what they can hold. Plan and state files contain resource attributes, and local state is a plaintext file ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). This project's files hold no secret, only a bucket's attributes, but the habit is the point: the repository ignores both, and neither is committed (`docs/architecture.md`, State Management).

---

**Q32. Would you publish a bucket name in a public repository?**

This one, yes, and with a reason. The bucket no longer exists (evidence section 4, block CLEANUP), it was private while it did, and its name says only what the project is. AWS advises to put nothing sensitive in a name, because it is visible in the URLs of the objects ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)). A name is not a secret, so the protection has to come from the settings and not from hiding it.

---

## Production Readiness

**Q33. What would you add before this bucket holds real data?**

In the order of decision 11 in `docs/design-decisions.md`: a lifecycle rule for noncurrent versions, a policy that refuses plain HTTP, and a record of requests, by server access logging or AWS CloudTrail data events ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)). Then the account's own public access settings (decision 2). Encryption with a key of your own comes in when the data needs its own access rules (decision 3).

---

**Q34. This project keeps state locally. Why, and what is the production answer?**

Locally because one person applies and destroys it in one sitting (`docs/design-decisions.md`, decision 9). The local backend keeps the state on the local file system and locks it with system APIs ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)), which helps nobody on another machine. The production answer is a remote backend with locking and encryption. With the S3 backend, HashiCorp highly recommends Bucket Versioning on the state bucket, so that the state can be recovered after an accident ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)). A bucket like this one is what that backend needs first.

---

**Q35. How would you run this for dev, staging and production?**

One configuration, one state per environment, and a name built from a prefix and the environment (`docs/design-decisions.md`, decision 5). The value of the `Project` tag is already a variable, `project_name` in `variables.tf`. Values can come from a variable definition file per environment, and a `-var` option on the command line takes precedence over the file ([Use input variables to add module arguments](https://developer.hashicorp.com/terraform/language/values/variables)). `force_destroy` is the one setting I would let differ, on for short-lived environments only (decision 7).

---

**Q36. How would you turn this project into a module?**

Move the three resources of `main.tf` into a folder of their own and make its variables the interface: `bucket_name` without a default, and a new variable for each setting that has to differ, such as `force_destroy`, which `main.tf` does not set today. The output `s3_bucket_name` stays. The `provider` block does not move with them: a module meant to be shared must not hold one ([Providers Within Modules](https://developer.hashicorp.com/terraform/language/modules/develop/providers)). The provider, with its default tags, belongs to the configuration that calls the module.

```hcl
module "app_data" {
  source      = "../modules/s3-bucket-baseline"
  bucket_name = "<your-bucket-name>"
}
```

The caller reads the name as `module.app_data.s3_bucket_name` ([module block reference](https://developer.hashicorp.com/terraform/language/block/module)). This is an example; the repository has no such module folder. For a bucket that already exists, a `moved` block tells Terraform about the new addresses, so that it does not destroy and create the bucket again ([Refactor modules](https://developer.hashicorp.com/terraform/language/modules/develop/refactoring)). Is it worth it? HashiCorp advises against modules that only wrap a single resource ([Creating Modules](https://developer.hashicorp.com/terraform/language/modules/develop)). Three resources that together mean "a private bucket with versions" are more than that, and decision 6 in `docs/design-decisions.md` names the moment: when several buckets need the same settings.

---

## DevOps and Platform Engineering

**Q37. "The apply succeeded" and "it works" are different claims. How did you separate them here?**

By three kinds of evidence. The apply shows that three resources were created (evidence section 1, block APPLY). The inspections show that each is configured as the code says, and which defaults the service added (evidence section 2, blocks I1 to I6). The behavior checks show what a user meets (evidence section 3, blocks B1 to B4).

| Claim | Proven by | Evidence |
|---|---|---|
| It was created | The apply summary and the state list | Section 1, block APPLY |
| It is configured as written | Six reads of the bucket's settings | Section 2, blocks I1 to I6 |
| A mistake can be undone | An overwrite and a delete, both taken back | Section 3, blocks B2 and B3 |
| A stranger cannot read | One object, read with and without credentials | Section 3, block B4 |

---

**Q38. `terraform destroy` fails on a versioned bucket that looks empty. Why, and how did this project handle it?**

A plain listing shows current objects only. Old versions and delete markers count as content, and all of them must be deleted before the bucket can be ([Emptying a general purpose bucket](https://docs.aws.amazon.com/AmazonS3/latest/userguide/empty-bucket.html)). `main.tf` sets no `force_destroy`, so Terraform does not do it (`docs/design-decisions.md`, decision 7). In deployment-01 the bucket was listed with all versions, the two that were there were deleted by their version IDs, the listing was read again and was empty, and then the destroy removed the three resources (evidence section 4, block DESTROY).

---

**Q39. How would you put a change to this bucket into a pipeline?**

Plan and apply as two steps with a review between them. The pipeline runs `terraform init -lockfile=readonly`, which leaves the lock file unchanged and still verifies the checksums ([terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)), and then `terraform plan` with `-input=false`, which turns the prompts off, and `-out` ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). A person reviews the saved plan; here that means the versioning status, the four settings and any line that would replace the bucket. The apply step runs that file and nothing else ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). After it, the reads of `docs/setup-guide.md`, step 7, run as a gate.

---

**Q40. How would you monitor and audit this bucket, and would it have to scale?**

With three things that answer three questions. `main.tf` has none of them today; `docs/design-decisions.md`, decision 11, says why the baseline leaves request logging out.

| Question | Service | What it gives |
|---|---|---|
| Who requested what? | Server access logging | Detailed records of the requests made to the bucket |
| Which object was read, written or deleted through the API? | AWS CloudTrail data events | Object-level activity, such as `GetObject`, `PutObject` and `DeleteObject` |
| Is the bucket still configured as intended? | AWS Config | Managed rules, among them `s3-bucket-versioning-enabled` and `s3-bucket-public-read-prohibited` |

All three are in the AWS best practices for Amazon S3 ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)). I would start with the third, because it goes on looking between two plans. What this project has is a check at one moment: six reads of the settings after the apply (evidence section 2, blocks I1 to I6). That proves the state at that moment and watches nothing afterwards. An auditor asks for records over time, so this project claims no compliance with any standard.

Scaling is not work for this code. Amazon S3 raises the request rate of a prefix by itself as the traffic grows; what helps it is a naming of the keys that spreads the requests over several prefixes ([Best practices design patterns: optimizing Amazon S3 performance](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html)). The code creates no object, so key names are the choice of whoever writes to the bucket.
