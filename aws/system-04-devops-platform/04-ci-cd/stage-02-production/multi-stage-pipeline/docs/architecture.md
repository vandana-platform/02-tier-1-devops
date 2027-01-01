# Architecture: Multi-Stage Pipeline

How the bucket, the event, the pipeline, the two builds and their roles are declared in Terraform, and which way a source takes until it is a checked artifact.

---

## Overview

This project provisions one pipeline on AWS CodePipeline with the stages Source, Build and Test, using Terraform. It serves as the **multi-stage delivery capability with versioned artifacts** of the DevOps Platform (`system-04`, `stage-02-production`).

```
Tier-1 DevOps
└── system-04-devops-platform
    └── 04-ci-cd
        └── stage-02-production
            └── multi-stage-pipeline
```

This document describes what the Terraform code in this folder declares. It is written from the code. What a deployment of it showed is in `README.md` and `docs/setup-guide.md`, each statement with its evidence.

---

## Infrastructure Components

The values below are the defaults of `variables.tf` and the values written in `main.tf`. `P` stands for `tier2-multi-stage-pipeline`.

```
Amazon S3
└── Bucket  P-<eight characters>      versioned, AES256, private, emptied by a destroy
    ├── source/source.zip             the source, uploaded by a person or a script
    ├── <pipeline>/source_out/...     the source of each run, written by the pipeline
    ├── <pipeline>/build_outp/...     the artifact of each run, written by Build
    ├── lifecycle rule                expire-old-versions: noncurrent versions, 30 days
    ├── policy                        Deny s3:* when the request is not over HTTPS
    └── events                        to Amazon EventBridge

Amazon EventBridge
└── Rule  P-source-uploaded           Object Created, this bucket, key source/source.zip
    └── Target  pipeline              with the role P-events-role

AWS CodePipeline
└── Pipeline  P-pipeline              V1, artifact store: the bucket
    ├── Stage Source                  Amazon S3, no polling        ──► source_output
    ├── Stage Build                   CodeBuild project P-build    ──► build_output
    └── Stage Test                    CodeBuild project P-test

AWS CodeBuild
├── Project  P-build                  amazonlinux-x86_64-standard:6.0, BUILD_GENERAL1_SMALL
└── Project  P-test                   the same image and size

Amazon CloudWatch Logs
├── Log group  /aws/codebuild/P-build    7 days
└── Log group  /aws/codebuild/P-test     7 days

AWS IAM
├── Role  P-codebuild-role            for CodeBuild, used by both projects
├── Role  P-pipeline-role             for CodePipeline
└── Role  P-events-role               for EventBridge

Not declared: a deploy stage, an approval, a notification, a source object, a customer
managed key, a build in a VPC.
```

What is not declared is left to the default of the service, or is left out on purpose (`docs/design-decisions.md`, decisions 3, 10 and 11).

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `main.tf` | All 21 resources, in this order: the bucket and its settings, the log groups, the role and the two projects of CodeBuild, the role and the pipeline of CodePipeline, and the event with its role. The two buildspecs are written in the projects |
| `variables.tf` | Five typed input variables, each with a description and a default |
| `outputs.tf` | Six outputs: names, one key and one ARN without an account number |
| `provider.tf` | The AWS provider, its region, and the default tags every taggable resource receives |
| `versions.tf` | The required Terraform version and the constraints of the AWS and the random provider |
| `.terraform.lock.hcl` | The exact provider versions and their checksums, written by `terraform init` |

The folder `source-sample/` holds one file that is no Terraform code: `app.txt`, the sample source. Its first line is `version=1.0.0`, its second a greeting.

---

## Resource Architecture

```
random_id.bucket_suffix
     │
     ▼
aws_s3_bucket.artifacts ──► its six settings
     │
     ├──► aws_iam_role_policy.codebuild ◄── aws_cloudwatch_log_group (build, test)
     │                                                 │
     │         aws_iam_role.codebuild ──► aws_codebuild_project (build, test)
     │                                                 │
     ├──► aws_iam_role_policy.pipeline ◄───────────────┤
     │         ▲                                       │
     │    aws_iam_role.pipeline                        ▼
     └───────────────────────────────────────► aws_codepipeline.main
     │                                                 │
     │                        aws_iam_role_policy.events (may start this pipeline)
     ▼                                                 ▼
aws_cloudwatch_event_rule.source_uploaded ──► aws_cloudwatch_event_target.pipeline
```

Most of the order follows from references. In two places it does not, and `depends_on` in `main.tf` gives the order. The policy of the bucket waits for the public access block. And the pipeline refers to neither role policy nor to the versioning of the bucket, although it starts a run as soon as it exists, so the two policies and the versioning are put before it. That orders the creation; it does not wait until AWS has put a policy into effect (`docs/design-decisions.md`, decision 3).

### `random_id` and `aws_s3_bucket`

| Attribute | Value |
|---|---|
| `byte_length` of `random_id.bucket_suffix` | 4, which gives eight characters |
| `bucket` | `var.project_name`, a hyphen and those characters |
| `force_destroy` | `true`: a destroy empties the bucket first |

### The six settings of the bucket

| Attribute | Value |
|---|---|
| `aws_s3_bucket_versioning` | `Enabled` |
| `aws_s3_bucket_server_side_encryption_configuration` | `AES256` as the default for new objects |
| `aws_s3_bucket_public_access_block` | All four settings `true` |
| `aws_s3_bucket_lifecycle_configuration` | Rule `expire-old-versions` on all objects: noncurrent versions go after `var.artifact_retention_days` days |
| `aws_s3_bucket_policy` | One statement: `Deny` `s3:*` to everybody when `aws:SecureTransport` is `false` |
| `aws_s3_bucket_notification` | `eventbridge = true` |

### `aws_cloudwatch_log_group`

| Attribute | `build` | `test` |
|---|---|---|
| `name` | `/aws/codebuild/` and the name of the Build project | `/aws/codebuild/` and the name of the Test project |
| `retention_in_days` | `var.log_retention_days` | The same |

### `aws_iam_role` and `aws_iam_role_policy`

| Attribute | `codebuild` | `pipeline` | `events` |
|---|---|---|---|
| May be assumed by | `codebuild.amazonaws.com` | `codepipeline.amazonaws.com` | `events.amazonaws.com` |
| Allowed on the bucket | Read, list and write objects | The same, and read its settings, tags and versions | Nothing |
| Allowed elsewhere | Write to the two log groups | Start and read builds of the two projects | Start this one pipeline |

### `aws_codebuild_project`

| Attribute | `build` | `test` |
|---|---|---|
| `image` | `aws/codebuild/amazonlinux-x86_64-standard:6.0` | The same |
| `compute_type`, `type`, `privileged_mode` | `BUILD_GENERAL1_SMALL`, `LINUX_CONTAINER`, `false` | The same |
| `source` and `artifacts` | `CODEPIPELINE` | `CODEPIPELINE`. Test hands on no artifact |
| Buildspec | Copies `app.txt` to `dist/`, writes its SHA-256 and a `version.txt` | Checks the SHA-256, the form of the version, and that both files name the same one |

### `aws_codepipeline`

| Attribute | Value |
|---|---|
| `pipeline_type` | `V1` |
| `artifact_store` | The bucket. No key is named |
| Stage Source | Provider `S3`, key `var.source_object_key`, `PollForSourceChanges` = `"false"` |
| Stage Build | Provider `CodeBuild`, from `source_output` to `build_output` |
| Stage Test | Provider `CodeBuild`, category `Test`, reads `build_output` |

### `aws_cloudwatch_event_rule` and `aws_cloudwatch_event_target`

| Attribute | Value |
|---|---|
| `event_pattern` | `aws.s3`, `Object Created`, the name of this bucket, the key `var.source_object_key` |
| Target | `aws_codepipeline.main`, with the role `events` |

---

## Data Flow

```
terraform CLI
     │  reads *.tf, variables and the lock file
     ▼
AWS provider ──► bucket, log groups, roles ──► builds ──► pipeline ──► rule and target
     │
     ▼
terraform.tfstate (local)  ──►  outputs:
artifact_bucket_name, artifact_bucket_arn, source_object_key, pipeline_name,
build_project_name, test_project_name
```

The way of one source:

```
upload of source/source.zip  ──►  Amazon S3 gives it a version ID
     │  event Object Created
     ▼
EventBridge rule, matches bucket and key  ──►  starts the pipeline under P-events-role
     │
     ▼
Source   takes the object, keeps its version ID as the revision of the run
     │   source_output
     ▼
Build    dist/app.txt, dist/app.txt.sha256, dist/version.txt with
     │   app_version=<line 1 of app.txt>   source_version=<version ID of the source>
     │   build_output
     ▼
Test     checksum ──► form of the version ──► same version in both files
     ├── all hold   ──►  the run succeeds
     └── one fails  ──►  the run fails, and no later stage would start
```

The pipeline writes its own objects into the same bucket. They raise events too, but under other keys, so the rule does not match them. CodePipeline shortens the names of its folders there, and that is no fault ([Troubleshooting CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/troubleshooting.html)).

---

## Tagging Strategy

| Tag | Value | Where it comes from |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-multi-stage-pipeline` | `default_tags` in `provider.tf` |
| `Tier` | `tier2` | `default_tags` in `provider.tf` |
| `ManagedBy` | `terraform` | `default_tags` in `provider.tf` |
| `Name` | The name of the resource; for the bucket `P-artifacts`, for a log group `P-build-logs` or `P-test-logs` | Each taggable resource in `main.tf` |

Ten of the 21 resources take tags: the bucket, the two log groups, the three roles, the two projects, the pipeline and the rule. The other eleven are settings, policies, the target and the random characters.

---

## State Management

The code declares no backend, so Terraform keeps state in `terraform.tfstate` in this folder. The repository's `.gitignore` excludes state files, saved plan files and variable files, and none is committed.

The state holds no secret of this project, because the project has none. It does hold the account number in many ARNs, so it stays private. Local state is enough for one person and a lab. For shared or long-lived use, configure a remote backend with locking and encryption before the first apply (`docs/design-decisions.md`, decision 11).

---

## Region

The region is the variable `aws_region`, default `us-east-1`. Everything is created there, the bucket included: a pipeline whose artifact bucket is in another Region fails ([Troubleshooting CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/troubleshooting.html)). No file names a zone.

```bash
terraform plan -var="aws_region=us-west-2"
```
