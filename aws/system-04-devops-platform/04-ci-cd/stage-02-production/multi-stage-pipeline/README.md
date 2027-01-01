# Multi-Stage Pipeline

Provisions one delivery pipeline on AWS CodePipeline with the stages Source, Build and Test, one versioned Amazon S3 bucket for its sources and artifacts, and an event that starts a run when a new source is uploaded, using Terraform as part of the **DevOps Platform infrastructure**.

The purpose of this project is to demonstrate how a pipeline can be provisioned using **Infrastructure as Code (IaC)** so that each artifact names the version of the source it was made from, and proven by inspection and by real runs: two sources that pass, and one that the Test stage stops.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-04: DevOps Platform |
| Capability Layer | 04-ci-cd |
| Infrastructure Stage | stage-02-production |

This project represents a **multi-stage delivery capability with versioned artifacts**. It ends after its Test stage and deploys nothing. What it leaves out is named in `docs/design-decisions.md`, decision 11.

---

## Resources Created

| Resource | Description |
|---|---|
| `random_id` | Eight characters that make the name of the bucket unique |
| `aws_s3_bucket` and its six settings | One private bucket for sources and artifacts: versioning, encryption, public access block, lifecycle rule, a policy that refuses plain HTTP, and events to Amazon EventBridge |
| `aws_cloudwatch_log_group` | Two groups for the logs of the builds, kept 7 days |
| `aws_iam_role`, `aws_iam_role_policy` | Three roles with one policy each: for the builds, for the pipeline and for the event |
| `aws_codebuild_project` | Two projects: Build makes the artifact, Test checks it |
| `aws_codepipeline` | The pipeline: Source, Build, Test |
| `aws_cloudwatch_event_rule`, `aws_cloudwatch_event_target` | The rule that starts the pipeline when a new source is uploaded |

That is 21 resources of 15 kinds. Terraform uploads no source: that is step 7 of `docs/setup-guide.md` (`docs/design-decisions.md`, decision 3).

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| Random provider | `~> 3.7`, locked at 3.8.1 | [hashicorp/random 3.8.1](https://registry.terraform.io/providers/hashicorp/random/3.8.1) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |

---

## Project Structure

```
multi-stage-pipeline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # The bucket, the log groups, the roles, the builds, the pipeline and the event
├── outputs.tf           # Output values
├── source-sample/       # app.txt, the sample source: a version line and a greeting
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region of everything |
| `project_name` | `string` | `tier2-multi-stage-pipeline` | Value of the `Project` tag and the base of every name |
| `artifact_retention_days` | `number` | `30` | Days until a noncurrent version of an object is removed |
| `log_retention_days` | `number` | `7` | Days the logs of the builds are kept |
| `source_object_key` | `string` | `source/source.zip` | Key of the source object. An upload under this key starts the pipeline |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -out=multi-stage-pipeline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply multi-stage-pipeline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy
```

> Nothing here costs money by the hour. Each run costs build minutes, two builds for a run that reaches Test, and the bucket and the logs cost a little for what they hold. **The destroy deletes the bucket with every version of every source and artifact**, because `force_destroy` is on (`docs/design-decisions.md`, decision 10). The rates and the cleanup are in step 11 of `docs/setup-guide.md`.

---

## Outputs

After a successful `terraform apply`, these values are returned:

| Output | Description |
|---|---|
| `artifact_bucket_name` | Name of the bucket for sources and artifacts |
| `artifact_bucket_arn` | ARN of the bucket. It holds no account number |
| `source_object_key` | Key whose upload starts the pipeline |
| `pipeline_name` | Name of the pipeline |
| `build_project_name` | Name of the CodeBuild project of the Build stage |
| `test_project_name` | Name of the CodeBuild project of the Test stage |

Output of deployment-01, placed by script from the evidence file:

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
artifact_bucket_arn = "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4"
artifact_bucket_name = "tier2-multi-stage-pipeline-5fb9d6b4"
build_project_name = "tier2-multi-stage-pipeline-build"
pipeline_name = "tier2-multi-stage-pipeline-pipeline"
source_object_key = "source/source.zip"
test_project_name = "tier2-multi-stage-pipeline-test"
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, recorded in `docs/evidence/multi-stage-pipeline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 21 added | Done | Section 1, block APPLY |
| I1: the pipeline is of the type V1, has Source, Build and Test in this order, and does not poll | PASS | Section 2, block I1 |
| I2: both builds use the named image and size, without privileged mode, with a log group each | PASS | Section 2, block I2 |
| I3: the bucket is versioned, encrypted and private, and refuses plain HTTP | PASS | Section 2, block I3 |
| I4: each of the three roles serves one service and has one policy without a wildcard action | PASS | Section 2, block I4 |
| I5: the rule matches a new object under the one source key and has this pipeline as its one target | PASS | Section 2, block I5 |
| I6: both log groups keep their logs for 7 days | PASS | Section 2, block I6 |
| I7: every resource that takes tags carries them | PASS | Section 2, block I7 |
| I8: a second plan says No changes | PASS | Section 2, block I8 |
| B1: the run the pipeline starts by itself fails in Source and starts no build | PASS | Section 3, block B1 |
| B2: one upload starts one run, and all three stages succeed | PASS | Section 3, block B2 |
| B3: the artifact holds the version of its source | PASS | Section 3, block B3 |
| B4: a second source gives a second artifact, and the first source and artifact can still be read | PASS | Section 3, block B4 |
| B5: a source without a valid version passes Build and is stopped by Test | PASS | Section 3, block B5 |
| B6: a request without credentials is refused, and by the policy simulator one over plain HTTP too | PASS | Section 3, block B6 |
| Destroy: the same 21 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the pipeline, the builds, the logs, the roles, the rule and the bucket are absent | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 8 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**The first run fails, right after the apply**

That run cannot succeed, because no source is uploaded yet. The error it ended with in deployment-01, and why its cause is not proven, is under Issues Faced During Implementation in `docs/troubleshooting.md`.

**An upload starts no run**

The events of the bucket need a few minutes after the apply, and the key must be the one of `source_object_key`. See section 3 of `docs/troubleshooting.md`.

**Test fails although Build succeeded**

The artifact did not pass a check, which is what Test is for. See section 5 of `docs/troubleshooting.md`.

---

## Learning Outcomes

- Starting a pipeline by an event in place of polling, with a rule that names the key, so that the pipeline's own artifacts start nothing
- Tying an artifact to its source by the version ID of Amazon S3, and proving it from both sides
- Writing a Test stage that can fail, and showing it with a source that must not pass
- Giving three services a role each, with the resources of this project and nothing else
- Naming what a pipeline without a deploy stage does not do
