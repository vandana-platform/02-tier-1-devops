# Design Decisions: Multi-Stage Pipeline

This document records the key design decisions made during the implementation of the Multi-Stage Pipeline module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. An Event Starts the Pipeline, and It Does Not Poll

**Decision:** `main.tf` sets `PollForSourceChanges = "false"`. The bucket sends its events to Amazon EventBridge, and a rule starts the pipeline when a new source object is created.

**Rationale:**
- AWS recommends events in place of polling, and with an event the polling must be off, or one change can start the pipeline twice ([Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html)). Leaving the setting out is not enough: its default is to poll, by the same page.
- The earlier code polled (`docs/troubleshooting.md`, Issues Faced During Implementation).
- The bucket can send its events to EventBridge itself, by one setting ([Enabling Amazon EventBridge](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-event-notifications-eventbridge.html)). No trail of AWS CloudTrail is needed for it.
- In deployment-01 each of three uploads started exactly one run, and each of these runs names `CloudWatchEvent` as its trigger (evidence section 3, blocks B2, B4 and B5).

**Comparison: ways to start this pipeline:**

| Way | What it needs | What speaks against it | Source |
|---|---|---|---|
| Polling | Nothing more | AWS recommends the event | [Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html) |
| An event of the bucket, as here | A setting, a rule, a target, a role and its policy | Five resources more, and a short wait after the apply | `main.tf`; [Enabling Amazon EventBridge](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-event-notifications-eventbridge.html) |
| By hand | A person or a script that starts it | An upload alone then does nothing | [Start a pipeline in CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/pipelines-about-starting.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The upload itself starts the run | After EventBridge is switched on, it takes around five minutes until it works ([Enabling Amazon EventBridge](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-event-notifications-eventbridge.html)) |
| What may start the pipeline is written in one rule | In rare cases a rule runs more than once for one event ([Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)) |

**When to change:** When the source moves from a bucket to a Git repository. Then the change detection of that source takes the place of the rule.

---

## 2. One Bucket, and a Rule That Names the Key

**Decision:** `main.tf` uses one bucket for the source and for the artifacts. The rule matches the name of the bucket and the one key `source/source.zip`, and no other object.

**Rationale:**
- The pipeline writes the source and the artifact of each run into the same bucket, and each of these writes is an event as well. A rule that named only the bucket would let every run start the next one. AWS warns of rules whose own result matches them again ([Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)).
- The key is the variable `source_object_key`, and the rule and the Source stage both read it. They cannot name different objects.
- In deployment-01 the pattern read back with both conditions (evidence section 2, block I5). The pipeline wrote a source and an artifact in each of three runs, and no further run started: each upload was counted until 60 seconds after its run had ended (evidence section 3, blocks B2, B4 and B5).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One bucket to protect, to tag and to remove | Whoever may write an object under this one key starts a run |
| Source and artifact lie side by side, each with its version | The roles of the pipeline and of the builds reach both |

**When to change:** When people outside the team upload sources. Then give the sources a bucket of their own, so that they get no permission on the artifacts.

---

## 3. Terraform Uploads No Source, and the First Run Cannot Succeed

**Decision:** `main.tf` declares no source object. The reader uploads the source after the apply, so the run that AWS starts by itself cannot succeed.

**Rationale:**
- AWS starts a run when a pipeline is created ([Start a pipeline in CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/pipelines-about-starting.html)). No source is there yet, so this run cannot succeed, and it starts no build that would cost money.
- A release is not infrastructure. If Terraform owned the object, every new source would be a change of the infrastructure, and the event would never be shown to work.
- In deployment-01 this run ended in the stage Source, with no build started (evidence section 3, block B1). **Its error was not the one expected.** The code of the error is `PermissionError`, and not a message about a missing object.
- The likely reason is that the new policy of the role was not yet in effect. IAM is eventually consistent: a change can take time until it is visible everywhere ([Troubleshoot IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot.html)). The same role read the source in the three later runs, and a second plan showed no change (evidence section 2, block I8). It is a reason that fits, and it is not proven.
- `depends_on` in `main.tf` puts both role policies and the versioning before the pipeline. It orders the creation. It does not wait until a policy is in effect.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The code describes the pipeline and not a release | The history of the pipeline begins with a failed run |
| The first upload proves the event | The guide needs a step for the upload |

**When to change:** When an alarm watches for failed runs. Then the first run of a new pipeline must not wake anybody.

---

## 4. Build Makes the Artifact, and Test Can Say No

**Decision:** Both buildspecs are written in `main.tf`. Build makes the artifact out of the source. Test checks the artifact and stops the run when a check fails.

**Rationale:**
- Build copies `app.txt`, writes its SHA-256 beside it, and writes `version.txt` with the version from the first line and the version of the source object. It does not judge the version.
- Test checks three things: the SHA-256, that the version has the form of three numbers with dots, and that both files name the same version.
- If a command of a phase fails, the phase fails and the commands after it are skipped ([Build specification reference for CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/build-spec-ref.html)). So each check is one command, and no script has to collect the results.
- A Test stage that cannot fail proves nothing. The earlier one printed a file and then the words "All tests passed" (`docs/troubleshooting.md`, Issues Faced During Implementation).
- In deployment-01 two sources passed. A third, whose first line was `version=one`, passed Build and failed in Test (evidence section 3, block B5).
- These are checks of an artifact. They are no test of an application, and this project does not claim one.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The build, the checks and the pipeline are read in one file | A change of a check is a change of the infrastructure and needs an apply |
| The sample needs no language and no package, so a run is short | A real project would bring its own buildspec in its source |

**When to change:** When the source is real code. Then keep the buildspecs with the code, and let Test run its tests.

---

## 5. An Artifact Carries the Version of Its Source

**Decision:** `main.tf` turns versioning on for the bucket. Build writes the variable `CODEBUILD_RESOLVED_SOURCE_VERSION` into the artifact, which here is the version ID of the source object.

**Rationale:**
- A source bucket must have versioning for this kind of pipeline ([Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html)).
- For a source that comes through CodePipeline, CodeBuild gives the source revision of the pipeline in that variable ([Environment variables in build environments](https://docs.aws.amazon.com/codebuild/latest/userguide/build-env-ref-env-vars.html)). Build stops when it is empty.
- So one question has an answer without a list kept by hand: which source is this artifact made from? In deployment-01 the version ID that Amazon S3 gave the upload, the revision of the run and the line in the artifact were the same (evidence section 3, blocks B2 and B3).
- A new source under the same key is a new version, and the older one can still be read by its version ID (evidence section 3, block B4).
- The artifacts do not need versions to stay apart. Each run wrote its artifact under a new name, so none replaced an older one (evidence section 3, block B4).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| From an artifact to its source in one step | Each version is stored, and charged, as a whole object ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)) |
| Older sources go after 30 days by the lifecycle rule | That rule removes noncurrent versions only. Artifacts have none, so they stay until the bucket goes |
| Nobody has to raise a number | The version ID says nothing to a person. The line `app_version` does, and a person writes it |

**When to change:** When artifacts pile up. Then add a lifecycle rule for the folders of the pipeline, with a time longer than anybody wants to go back.

---

## 6. A Named Image on the Smallest Machine

**Decision:** Both projects in `main.tf` use the image `aws/codebuild/amazonlinux-x86_64-standard:6.0` on `BUILD_GENERAL1_SMALL`, without privileged mode.

**Rationale:**
- Names with `amazonlinux2` are older names of the same images and still work ([EC2 compute images](https://docs.aws.amazon.com/codebuild/latest/userguide/ec2-compute-images.html)). The earlier code used one of them, with version 5.0. The code now has the current name, and version 6.0.
- The builds use a shell and a few standard commands. The smallest size is enough: no build of deployment-01 took longer than 6 seconds in the sum of its phases (evidence section 3, blocks B2, B4 and B5).
- Privileged mode is for builds that make container images. Nothing here does.
- **A known limit: the host.** The image is what a build sees; under it runs a host that AWS provides. For both projects the host is Amazon Linux 2, and the console recommends Amazon Linux 2023 (`docs/setup-guide.md`, step 8). CodeBuild has a setting for it, the host kernel: `LINUX_KERNEL_4` is Amazon Linux 2 and `LINUX_KERNEL_6` is Amazon Linux 2023, and the image stays what it is ([ProjectEnvironment](https://docs.aws.amazon.com/codebuild/latest/APIReference/API_ProjectEnvironment.html)). The provider 5.100.0, which the lock file holds, has no argument for it ([aws_codebuild_project](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/codebuild_project)).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The image is the same until somebody changes the line | Nobody is told when a newer version comes |
| A low price for a build minute (`docs/setup-guide.md`, step 11) | A build that needs memory or many cores would be slow here |

**Recommended next step:** Take up a provider version that has an argument for the host kernel, as a change of its own with a new lock file, set `LINUX_KERNEL_6`, and run the three sources again.

---

## 7. A Pipeline of the Type V1

**Decision:** `main.tf` sets `pipeline_type = "V1"`.

**Rationale:**
- V1 is also what the provider takes when nothing is written ([aws_codepipeline](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/codepipeline)). It is written down because the two types differ in what they can do and in how they are paid.
- This project uses nothing that only V2 has.
- The price fits a short life. AWS takes USD 1.00 per month for an active V1 pipeline. Active means that it is older than 30 days and that at least one change ran through it in that month ([AWS CodePipeline pricing](https://aws.amazon.com/codepipeline/pricing/)).

**Comparison: the two types:**

| Point | V1 | V2 | Source |
|---|---|---|---|
| Variables of the pipeline, triggers with filters, rollback of a stage | No | Yes | [What type of pipeline is right for me?](https://docs.aws.amazon.com/codepipeline/latest/userguide/pipeline-types-planning.html) |
| Runs that wait in a queue, or run side by side | No | Yes | [How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html) |
| Price | For each active pipeline and month | For each minute an action runs | [AWS CodePipeline pricing](https://aws.amazon.com/codepipeline/pricing/) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One fixed price, whatever the number of runs | A pipeline that runs twice a month costs as much as a busy one |
| Nothing in the code that nothing uses | When two sources come quickly, a newer run can overtake one that waits ([How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html)) |

**When to change:** When every source must run, none may be overtaken, or a stage must go back by itself. Those need V2.

---

## 8. Three Roles, Each With the Resources of This Project Only

**Decision:** `main.tf` declares one role for CodeBuild, one for CodePipeline and one for EventBridge. Each can be assumed by that one service, and each statement names its actions and its resources.

**Rationale:**
- The role of the event may start this one pipeline and nothing else. It is the only thing EventBridge has to do here.
- The role of the builds may write to the two log groups of this project. The earlier code allowed it on every log group of the account (`docs/troubleshooting.md`, Issues Faced During Implementation).
- It may not create a log group. So a late build cannot bring a group back after the destroy.
- The role of the pipeline has the seven read actions that AWS lists for this source ([Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html)), and it may list the bucket and write into it.
- In deployment-01 every statement read back as written, with no managed policy and no wildcard action (evidence section 2, block I4).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A mistake in a build reaches this bucket and two log groups, and nothing else | A build that needs another service fails until somebody adds the permission |
| Who may do what is read in one file | Both projects share one role, so Test may write where only Build has to |
| No statement for a whole service | On the bucket the role of the builds is not limited to a folder. A build could write a new source and start the pipeline again |

**Production mitigations:**
1. Limit the role of the builds to the folders it needs: read the sources, write the artifacts, and never write under the key of the source.
2. Give Test a role of its own that only reads.
3. Use a deny for the key of the source in the bucket policy, with the people or the system that upload as the exception.

---

## 9. The Log Groups Belong to the Code

**Decision:** `main.tf` declares a log group for each of the two projects, kept for 7 days, and names it in the project.

**Rationale:**
- A group that CodeBuild makes by itself belongs to nobody: Terraform does not know it, and a destroy leaves it behind. This account had two such groups of an earlier life of this project (`docs/troubleshooting.md`, Issues Faced During Implementation).
- A log group keeps its events for ever unless a retention is set ([PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html)).
- In deployment-01 both groups read back with 7 days (evidence section 2, block I6), and after the destroy none was left (evidence section 4, block CLEANUP).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The destroy removes the logs with the rest | The logs of a failed build are gone with the destroy, or after a week |
| The role of the builds needs no permission to create a group | The names stand in two places that must agree. The code takes them from one |

**When to change:** When a rule asks for longer records. Then raise `log_retention_days`, or send the logs to a place that outlives the project.

---

## 10. A Private Bucket That Refuses Plain HTTP and Goes With Everything in It

**Decision:** The bucket in `main.tf` has all four settings of the public access block on, a policy that denies every request without HTTPS, `AES256` as its default encryption, and `force_destroy = true`.

**Rationale:**
- A policy that denies requests without TLS is a recommendation of AWS ([Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)). It only refuses and gives nobody a permission.
- In deployment-01 a request without credentials was refused over HTTPS. Plain HTTP was shown by the IAM policy simulator with the real policy, and not by a real request, because a signed request over plain HTTP would show the ID of an access key on the network (evidence section 3, block B6).
- The source object had the default of the bucket, `AES256`. The artifact was encrypted with the AWS managed key `aws/s3` (evidence section 2, block I3). CodePipeline does that when no key is named ([Configure server-side encryption for artifacts stored in Amazon S3 for CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/S3-artifact-encryption.html)).
- `force_destroy` empties the bucket when it is destroyed, and what it deletes cannot be recovered ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)). That is right for a lab whose bucket holds three samples.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One `terraform destroy` removes everything | One `terraform destroy` removes every source and every artifact |
| No key to pay for and to look after | Who may use the key cannot be limited by this project, and another account cannot be let in by it |

**Production mitigations:**
1. Set `force_destroy = false`, so that a destroy stops at a bucket that is not empty.
2. Name a customer managed key in the artifact store of the pipeline, when other accounts must read the artifacts or the use of the key must be limited.
3. Keep a copy of released artifacts in a place this project cannot delete.

---

## 11. It Ends After Test, and the State Stays Local

**Decision:** The pipeline in `main.tf` has no stage after Test. The `terraform` block in `versions.tf` declares no backend, so the state is the file `terraform.tfstate` in this folder.

**Rationale:**
- The subject of this project is the way from a source to a checked artifact with a version. A deploy stage needs something to deploy to, and that would be most of the code.
- There is no approval and no message when a run fails. Nobody waits for the result of a lab.
- A remote backend such as the one for Amazon S3 can lock the state ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)), which matters when more than one person works on it. This project has one user and one short life.
- `versions.tf` requires Terraform `>= 1.5.0`, the AWS provider `~> 5.0` and the random provider `~> 3.7`. The lock file holds the exact versions, so that the next `terraform init` takes the same ones ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Few parts, and each one is shown to work | It is no continuous delivery: nothing is delivered |
| No bucket for the state has to exist first | If the file is lost, Terraform no longer knows what it made |

**Production mitigations:**
1. Move the state into a remote backend with locking and encryption, before a second person works on it.
2. Add a message for failed runs, so that nobody has to look.
3. Add a deploy stage for a test environment, then an approval, then production. An approval action holds the run until somebody with the permission agrees ([How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html)).
