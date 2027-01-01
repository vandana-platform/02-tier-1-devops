# Setup Guide: Multi-Stage Pipeline

Step-by-step instructions to deploy, run, verify, and tear down the Multi-Stage Pipeline using Terraform.

This module provisions one pipeline on AWS CodePipeline with the stages Source, Build and Test and one versioned bucket. It demonstrates how an upload starts a run, how an artifact carries the version of its source, and how a Test stage stops what must not pass, as part of the DevOps Platform. Three sources are uploaded in this guide: two that pass and one that must fail.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/multi-stage-pipeline-deployment-01.txt` and followed by its source. The account ID is masked as `<AWS_ACCOUNT_ID>`, also inside each ARN, and the name of the user of the command line as `<REDACTED_USER>`. The name of the bucket with its random end, version IDs, run IDs and build IDs are shown as they were and will differ in your account. The deployment's scripts added `-input=false` and `-no-color` to the plan and the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The shell functions, the variables such as `$BUCKET` and the lookups that fill them were not part of deployment-01; its scripts ran the commands that stand in the output blocks.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| Providers | AWS `~> 5.0`, locked at 5.100.0, and random `~> 3.7`, locked at 3.8.1, by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| `bash`, `zip`, `unzip` | For the upload of step 7 and the look into the artifacts in step 9 |
| Permissions | In Amazon S3: create, configure, read, tag and delete a bucket, and read, write and delete its objects and their versions. In AWS CodePipeline: create, read, tag and delete a pipeline and read its runs. In AWS CodeBuild: create, read, tag and delete a project and read its builds. In Amazon EventBridge: create, describe, tag and delete a rule with its targets. In Amazon CloudWatch Logs: create, describe, tag and delete a log group and set its retention. In IAM: create, read, tag and delete a role with an inline policy, pass these three roles to their services, and for check B6 use the policy simulator |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-04-devops-platform/04-ci-cd/stage-02-production/multi-stage-pipeline
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active, then see that the build image is offered there:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
aws codebuild list-curated-environment-images --query "platforms[].languages[].images[?name=='aws/codebuild/amazonlinux-x86_64-standard:6.0'].name | []" --output json
```

> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat. Use a named profile; do not export access keys into the shell.

---

## 3. Initialize Terraform

Downloads the providers at the versions the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
+ provider registry.terraform.io/hashicorp/random v3.8.1
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 1, block VERSIONS.*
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

Saves the plan to a file, so that what you review is exactly what is applied:

```bash
terraform plan -out=multi-stage-pipeline-deployment-01.tfplan
terraform show -no-color multi-stage-pipeline-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **21 to add**. Before you go on, read the plan in full with `terraform show multi-stage-pipeline-deployment-01.tfplan`: every statement of the three roles, the policy and the public access block of the bucket, the pattern of the rule, and `PollForSourceChanges`.

> The plan holds the account number and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because it takes the plan file as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)):

```bash
terraform apply multi-stage-pipeline-deployment-01.tfplan
```

Expected output of the apply:

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color multi-stage-pipeline-deployment-01.tfplan
Apply complete! Resources: 21 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 21, from terraform state list; the data sources are left out:
  aws_cloudwatch_event_rule.source_uploaded
  aws_cloudwatch_event_target.pipeline
  aws_cloudwatch_log_group.build
  aws_cloudwatch_log_group.test
  aws_codebuild_project.build
  aws_codebuild_project.test
  aws_codepipeline.main
  aws_iam_role.codebuild
  aws_iam_role.events
  aws_iam_role.pipeline
  aws_iam_role_policy.codebuild
  aws_iam_role_policy.events
  aws_iam_role_policy.pipeline
  aws_s3_bucket.artifacts
  aws_s3_bucket_lifecycle_configuration.artifacts
  aws_s3_bucket_notification.artifacts
  aws_s3_bucket_policy.artifacts
  aws_s3_bucket_public_access_block.artifacts
  aws_s3_bucket_server_side_encryption_configuration.artifacts
  aws_s3_bucket_versioning.artifacts
  random_id.bucket_suffix
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

Nothing of this costs money by the hour. The pipeline starts one run by itself as soon as it exists. Without a source it cannot succeed, and it starts no build. Decision 3 of `docs/design-decisions.md` says with which error it ended in deployment-01, and that the reason is not proven.

> If the apply fails or is interrupted, some resources can already exist. Run `terraform destroy` to remove what the state lists. Section 7 of `docs/troubleshooting.md` says what to do when a resource exists and the state does not list it.

---

## 7. Upload the Sources

Makes three sources out of `source-sample/app.txt`, uploads them one after the other, and waits for the run of each. **Each run costs two builds.**

Wait 15 minutes after the apply first. AWS recommends that time between switching versioning on and the first write ([Enabling versioning on buckets](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)), and the events of the bucket need around five minutes ([Enabling Amazon EventBridge](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-event-notifications-eventbridge.html)). An upload made earlier may start no run.

```bash
P=tier2-multi-stage-pipeline
BUCKET=$(terraform output -raw artifact_bucket_name)
KEY=$(terraform output -raw source_object_key)
WORK=$(mktemp -d)
VERSIONS=(); RUNS=()

# run_source <number> <version>: changes the first line of app.txt, uploads it as a zip, waits up to 20 minutes for the run
run_source() {
  sed "1s/.*/version=$2/" source-sample/app.txt > "$WORK/app.txt"
  rm -f "$WORK/source-$1.zip"
  zip -jq "$WORK/source-$1.zip" "$WORK/app.txt"
  VERSIONS[$1]=$(aws s3api put-object --bucket "$BUCKET" --key "$KEY" --body "$WORK/source-$1.zip" --query VersionId --output text)
  local status=None
  for _ in $(seq 1 80); do
    sleep 15
    read -r RUNS[$1] status <<< "$(aws codepipeline list-pipeline-executions --pipeline-name "$P-pipeline" --query "pipelineExecutionSummaries[?sourceRevisions[0].revisionId=='${VERSIONS[$1]}'] | [0].[pipelineExecutionId,status]" --output text)"
    case "$status" in Succeeded|Failed) break ;; esac
  done
  echo "source $1, version=$2: run ${RUNS[$1]}, $status"
}

run_source 1 1.0.0
run_source 2 1.1.0
run_source 3 one
```

The first two must end with `Succeeded` and the third with `Failed`: its first line is no version, and Test stops it. What each run did is read in step 9. Keep this shell open, because steps 8 and 9 use its variables.

> If the line says `None`, the upload started no run. Do not upload again before you have read section 3 of `docs/troubleshooting.md`.

---

## 8. Verify the Pipeline and Its Resources in AWS

### Via AWS CLI

The pipeline, its type, its stages in order, and that it does not poll:

```bash
aws codepipeline get-pipeline --name "$P-pipeline" --query 'pipeline.{Name:name,Type:pipelineType,Bucket:artifactStore.location,Stages:stages[].{Stage:name,Provider:actions[0].actionTypeId.provider,Project:actions[0].configuration.ProjectName,SourceKey:actions[0].configuration.S3ObjectKey,Polling:actions[0].configuration.PollForSourceChanges}}' --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I1 -->
```text
$ aws codepipeline get-pipeline --name tier2-multi-stage-pipeline-pipeline --query 'pipeline.{Name:name,Type:pipelineType,Bucket:artifactStore.location,Stages:stages[].{Stage:name,Provider:actions[0].actionTypeId.provider,Actions:length(actions),Project:actions[0].configuration.ProjectName,SourceKey:actions[0].configuration.S3ObjectKey,Polling:actions[0].configuration.PollForSourceChanges}}' --output json
{
    "Name": "tier2-multi-stage-pipeline-pipeline",
    "Type": "V1",
    "Bucket": "tier2-multi-stage-pipeline-5fb9d6b4",
    "Stages": [
        {
            "Stage": "Source",
            "Provider": "S3",
            "Actions": 1,
            "Project": null,
            "SourceKey": "source/source.zip",
            "Polling": "false"
        },
        {
            "Stage": "Build",
            "Provider": "CodeBuild",
            "Actions": 1,
            "Project": "tier2-multi-stage-pipeline-build",
            "SourceKey": null,
            "Polling": null
        },
        {
            "Stage": "Test",
            "Provider": "CodeBuild",
            "Actions": 1,
            "Project": "tier2-multi-stage-pipeline-test",
            "SourceKey": null,
            "Polling": null
        }
    ]
}
result of I1: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The two projects of CodeBuild:

```bash
aws codebuild batch-get-projects --names "$P-build" "$P-test" --query 'sort_by(projects,&name)[].{Name:name,Image:environment.image,Compute:environment.computeType,Privileged:environment.privilegedMode,LogGroup:logsConfig.cloudWatchLogs.groupName}' --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I2 -->
```text
$ aws codebuild batch-get-projects --names tier2-multi-stage-pipeline-build tier2-multi-stage-pipeline-test --query 'sort_by(projects,&name)[].{Name:name,Image:environment.image,Compute:environment.computeType,Kind:environment.type,Privileged:environment.privilegedMode,Variables:length(environment.environmentVariables),LogGroup:logsConfig.cloudWatchLogs.groupName,Role:serviceRole}' --output json
[
    {
        "Name": "tier2-multi-stage-pipeline-build",
        "Image": "aws/codebuild/amazonlinux-x86_64-standard:6.0",
        "Compute": "BUILD_GENERAL1_SMALL",
        "Kind": "LINUX_CONTAINER",
        "Privileged": false,
        "Variables": 0,
        "LogGroup": "/aws/codebuild/tier2-multi-stage-pipeline-build",
        "Role": "arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-multi-stage-pipeline-codebuild-role"
    },
    {
        "Name": "tier2-multi-stage-pipeline-test",
        "Image": "aws/codebuild/amazonlinux-x86_64-standard:6.0",
        "Compute": "BUILD_GENERAL1_SMALL",
        "Kind": "LINUX_CONTAINER",
        "Privileged": false,
        "Variables": 0,
        "LogGroup": "/aws/codebuild/tier2-multi-stage-pipeline-test",
        "Role": "arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-multi-stage-pipeline-codebuild-role"
    }
]
result of I2: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The bucket: versioning, encryption, public access, the lifecycle rule, the events and the policy. The last command names the encryption of one artifact, which is another one than that of the source (`docs/design-decisions.md`, decision 10):

```bash
aws s3api get-bucket-versioning --bucket "$BUCKET" --query Status --output json
aws s3api get-bucket-encryption --bucket "$BUCKET" --query 'ServerSideEncryptionConfiguration.Rules[].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output json
aws s3api get-public-access-block --bucket "$BUCKET" --query PublicAccessBlockConfiguration --output json
aws s3api get-bucket-lifecycle-configuration --bucket "$BUCKET" --query 'Rules[].{Rule:ID,Status:Status,NoncurrentDays:NoncurrentVersionExpiration.NoncurrentDays}' --output json
aws s3api get-bucket-notification-configuration --bucket "$BUCKET" --output json
aws s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text
ARTIFACT=$(aws codepipeline list-action-executions --pipeline-name "$P-pipeline" --filter pipelineExecutionId="${RUNS[1]}" --query "actionExecutionDetails[?stageName=='Build'] | [0].output.outputArtifacts[0].s3location.key" --output text)
aws s3api head-object --bucket "$BUCKET" --key "$ARTIFACT" --query ServerSideEncryption --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I3 -->
```text
$ aws s3api get-bucket-versioning --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query Status --output json
"Enabled"
$ aws s3api get-bucket-encryption --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query 'ServerSideEncryptionConfiguration.Rules[].ApplyServerSideEncryptionByDefault.SSEAlgorithm' --output json
[
    "AES256"
]
$ aws s3api get-public-access-block --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query PublicAccessBlockConfiguration --output json
{
    "BlockPublicAcls": true,
    "IgnorePublicAcls": true,
    "BlockPublicPolicy": true,
    "RestrictPublicBuckets": true
}
$ aws s3api get-bucket-lifecycle-configuration --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query 'Rules[].{Rule:ID,Status:Status,NoncurrentDays:NoncurrentVersionExpiration.NoncurrentDays,CurrentExpires:Expiration.Days}' --output json
[
    {
        "Rule": "expire-old-versions",
        "Status": "Enabled",
        "NoncurrentDays": 30,
        "CurrentExpires": null
    }
]
$ aws s3api get-bucket-notification-configuration --bucket tier2-multi-stage-pipeline-5fb9d6b4 --output json
{
    "EventBridgeConfiguration": {}
}
$ aws s3api get-bucket-policy --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query Policy --output json
the one statement of it: {"Action": "s3:*", "Condition": {"Bool": {"aws:SecureTransport": "false"}}, "Effect": "Deny", "Principal": "*", "Resource": ["arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*", "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4"]}
$ aws s3api head-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key source/source.zip --query '{Encryption:ServerSideEncryption}' --output json
{
    "Encryption": "AES256"
}
the source object is encrypted with AES256, with no key of AWS KMS. Read as it is; the result of I3 does not rest on it
$ aws s3api head-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key tier2-multi-stage-pi/build_outp/WTh9pVO --query '{Encryption:ServerSideEncryption}' --output json
{
    "Encryption": "aws:kms"
}
the artifact of the first run is encrypted with aws:kms, with the key alias/aws/s3. Read as it is; the result of I3 does not rest on it
result of I3: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The three roles: who may assume each, and every statement of its one policy (`docs/design-decisions.md`, decision 8). Read each `Resource`. The last command of each round must return an empty list:

```bash
for ROLE in codebuild pipeline events; do
  aws iam get-role --role-name "$P-$ROLE-role" --query Role.AssumeRolePolicyDocument.Statement --output json
  aws iam get-role-policy --role-name "$P-$ROLE-role" --policy-name "$P-$ROLE-policy" --query PolicyDocument.Statement --output json
  aws iam list-attached-role-policies --role-name "$P-$ROLE-role" --query 'AttachedPolicies[].PolicyName' --output json
done
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I4 -->
```text
$ aws iam get-role --role-name tier2-multi-stage-pipeline-codebuild-role --query Role.AssumeRolePolicyDocument.Statement --output json
[
    {
        "Effect": "Allow",
        "Principal": {
            "Service": "codebuild.amazonaws.com"
        },
        "Action": "sts:AssumeRole"
    }
]
$ aws iam list-attached-role-policies --role-name tier2-multi-stage-pipeline-codebuild-role --query 'AttachedPolicies[].PolicyName' --output json
[]
$ aws iam list-role-policies --role-name tier2-multi-stage-pipeline-codebuild-role --query PolicyNames --output json
[
    "tier2-multi-stage-pipeline-codebuild-policy"
]
$ aws iam get-role-policy --role-name tier2-multi-stage-pipeline-codebuild-role --policy-name tier2-multi-stage-pipeline-codebuild-policy --query PolicyDocument.Statement --output json
[
    {
        "Action": [
            "logs:PutLogEvents",
            "logs:CreateLogStream"
        ],
        "Effect": "Allow",
        "Resource": [
            "arn:aws:logs:us-east-1:<AWS_ACCOUNT_ID>:log-group:/aws/codebuild/tier2-multi-stage-pipeline-test:*",
            "arn:aws:logs:us-east-1:<AWS_ACCOUNT_ID>:log-group:/aws/codebuild/tier2-multi-stage-pipeline-build:*"
        ]
    },
    {
        "Action": [
            "s3:PutObject",
            "s3:ListBucket",
            "s3:GetObjectVersion",
            "s3:GetObject"
        ],
        "Effect": "Allow",
        "Resource": [
            "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*",
            "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4"
        ]
    }
]
$ aws iam get-role --role-name tier2-multi-stage-pipeline-pipeline-role --query Role.AssumeRolePolicyDocument.Statement --output json
[
    {
        "Effect": "Allow",
        "Principal": {
            "Service": "codepipeline.amazonaws.com"
        },
        "Action": "sts:AssumeRole"
    }
]
$ aws iam list-attached-role-policies --role-name tier2-multi-stage-pipeline-pipeline-role --query 'AttachedPolicies[].PolicyName' --output json
[]
$ aws iam list-role-policies --role-name tier2-multi-stage-pipeline-pipeline-role --query PolicyNames --output json
[
    "tier2-multi-stage-pipeline-pipeline-policy"
]
$ aws iam get-role-policy --role-name tier2-multi-stage-pipeline-pipeline-role --policy-name tier2-multi-stage-pipeline-pipeline-policy --query PolicyDocument.Statement --output json
[
    {
        "Action": [
            "s3:PutObject",
            "s3:ListBucket",
            "s3:GetObjectVersionTagging",
            "s3:GetObjectVersion",
            "s3:GetObjectTagging",
            "s3:GetObject",
            "s3:GetBucketVersioning",
            "s3:GetBucketLocation",
            "s3:GetBucketAcl"
        ],
        "Effect": "Allow",
        "Resource": [
            "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*",
            "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4"
        ]
    },
    {
        "Action": [
            "codebuild:StartBuild",
            "codebuild:BatchGetBuilds"
        ],
        "Effect": "Allow",
        "Resource": [
            "arn:aws:codebuild:us-east-1:<AWS_ACCOUNT_ID>:project/tier2-multi-stage-pipeline-test",
            "arn:aws:codebuild:us-east-1:<AWS_ACCOUNT_ID>:project/tier2-multi-stage-pipeline-build"
        ]
    }
]
$ aws iam get-role --role-name tier2-multi-stage-pipeline-events-role --query Role.AssumeRolePolicyDocument.Statement --output json
[
    {
        "Effect": "Allow",
        "Principal": {
            "Service": "events.amazonaws.com"
        },
        "Action": "sts:AssumeRole"
    }
]
$ aws iam list-attached-role-policies --role-name tier2-multi-stage-pipeline-events-role --query 'AttachedPolicies[].PolicyName' --output json
[]
$ aws iam list-role-policies --role-name tier2-multi-stage-pipeline-events-role --query PolicyNames --output json
[
    "tier2-multi-stage-pipeline-events-policy"
]
$ aws iam get-role-policy --role-name tier2-multi-stage-pipeline-events-role --policy-name tier2-multi-stage-pipeline-events-policy --query PolicyDocument.Statement --output json
[
    {
        "Action": "codepipeline:StartPipelineExecution",
        "Effect": "Allow",
        "Resource": "arn:aws:codepipeline:us-east-1:<AWS_ACCOUNT_ID>:tier2-multi-stage-pipeline-pipeline"
    }
]
result of I4: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The rule and its target. The pattern must name both the bucket and the key (`docs/design-decisions.md`, decision 2):

```bash
aws events describe-rule --name "$P-source-uploaded" --query EventPattern --output text
aws events list-targets-by-rule --rule "$P-source-uploaded" --query 'Targets[].{Id:Id,Arn:Arn,RoleArn:RoleArn}' --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I5 -->
```text
$ aws events describe-rule --name tier2-multi-stage-pipeline-source-uploaded --query '{Name:Name,State:State}' --output json
{
    "Name": "tier2-multi-stage-pipeline-source-uploaded",
    "State": "ENABLED"
}
$ aws events describe-rule --name tier2-multi-stage-pipeline-source-uploaded --query EventPattern --output text
{"detail":{"bucket":{"name":["tier2-multi-stage-pipeline-5fb9d6b4"]},"object":{"key":["source/source.zip"]}},"detail-type":["Object Created"],"source":["aws.s3"]}
$ aws events list-targets-by-rule --rule tier2-multi-stage-pipeline-source-uploaded --query 'Targets[].{Id:Id,Arn:Arn,RoleArn:RoleArn}' --output json
[
    {
        "Id": "pipeline",
        "Arn": "arn:aws:codepipeline:us-east-1:<AWS_ACCOUNT_ID>:tier2-multi-stage-pipeline-pipeline",
        "RoleArn": "arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-multi-stage-pipeline-events-role"
    }
]
result of I5: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

The log groups and how long they keep their logs:

```bash
aws logs describe-log-groups --log-group-name-prefix "/aws/codebuild/$P" --query 'logGroups[].{Group:logGroupName,Days:retentionInDays}' --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I6 -->
```text
$ aws logs describe-log-groups --log-group-name-prefix /aws/codebuild/tier2-multi-stage-pipeline --query 'logGroups[].{Group:logGroupName,Days:retentionInDays}' --output json
[
    {
        "Group": "/aws/codebuild/tier2-multi-stage-pipeline-build",
        "Days": 7
    },
    {
        "Group": "/aws/codebuild/tier2-multi-stage-pipeline-test",
        "Days": 7
    }
]
result of I6: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I6.*
<!-- /evidence -->

The tags. Each service has a call of its own. One of each kind; the evidence holds one for every resource:

```bash
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
aws s3api get-bucket-tagging --bucket "$BUCKET" --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
aws codepipeline list-tags-for-resource --resource-arn "arn:aws:codepipeline:$AWS_REGION:$ACCOUNT:$P-pipeline" --query 'sort_by(tags,&key)[].[key,value]' --output json
aws events list-tags-for-resource --resource-arn "arn:aws:events:$AWS_REGION:$ACCOUNT:rule/$P-source-uploaded" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws codebuild batch-get-projects --names "$P-build" --query 'sort_by(projects[0].tags,&key)[].[key,value]' --output json
aws iam list-role-tags --role-name "$P-codebuild-role" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws logs list-tags-for-resource --resource-arn "arn:aws:logs:$AWS_REGION:$ACCOUNT:log-group:/aws/codebuild/$P-build" --query tags --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I7 -->
```text
$ aws s3api get-bucket-tagging --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query 'sort_by(TagSet,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-artifacts"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws codepipeline list-tags-for-resource --resource-arn arn:aws:codepipeline:us-east-1:<AWS_ACCOUNT_ID>:tier2-multi-stage-pipeline-pipeline --query 'sort_by(tags,&key)[].[key,value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-pipeline"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws events list-tags-for-resource --resource-arn arn:aws:events:us-east-1:<AWS_ACCOUNT_ID>:rule/tier2-multi-stage-pipeline-source-uploaded --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-source-uploaded"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws codebuild batch-get-projects --names tier2-multi-stage-pipeline-build --query 'sort_by(projects[0].tags,&key)[].[key,value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-build"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws codebuild batch-get-projects --names tier2-multi-stage-pipeline-test --query 'sort_by(projects[0].tags,&key)[].[key,value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-test"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-role-tags --role-name tier2-multi-stage-pipeline-codebuild-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-codebuild-role"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-role-tags --role-name tier2-multi-stage-pipeline-pipeline-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-pipeline-role"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-role-tags --role-name tier2-multi-stage-pipeline-events-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-multi-stage-pipeline-events-role"
    ],
    [
        "Project",
        "tier2-multi-stage-pipeline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws logs list-tags-for-resource --resource-arn arn:aws:logs:us-east-1:<AWS_ACCOUNT_ID>:log-group:/aws/codebuild/tier2-multi-stage-pipeline-build --query tags --output json
{
    "Project": "tier2-multi-stage-pipeline",
    "ManagedBy": "terraform",
    "Tier": "tier2",
    "Name": "tier2-multi-stage-pipeline-build-logs"
}
$ aws logs list-tags-for-resource --resource-arn arn:aws:logs:us-east-1:<AWS_ACCOUNT_ID>:log-group:/aws/codebuild/tier2-multi-stage-pipeline-test --query tags --output json
{
    "Project": "tier2-multi-stage-pipeline",
    "ManagedBy": "terraform",
    "Tier": "tier2",
    "Name": "tier2-multi-stage-pipeline-test-logs"
}
10 of the 21 resources take tags. The other 11 are settings of the bucket, policies inside the roles, the target of the rule, and the random suffix
result of I7: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I7.*
<!-- /evidence -->

A second plan, which reads every resource again. It must end with exit code 0:

```bash
terraform plan -detailed-exitcode > /dev/null; echo "exit code $?"
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 2 block I8 -->
```text
$ terraform plan -input=false -no-color -detailed-exitcode
  ended with exit code 0; No changes. Your infrastructure matches the configuration.
  read after 3 of 3 uploads; 0 is the exit code for no difference
result of I8: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 2, block I8.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, after the three uploads and while the resources existed, and each label and value was read there. They are a reader's guide; the evidence is the CLI checks.

> **These pages show your account ID.** It stands in the account menu at the top right on every page, and also:
> - on the page of a build project: in **Service role**, and in the links of the build list
> - on the tab **Properties** of the bucket: in two links at the bottom
> - on the pages of the event bus and the rule: in every ARN, also in the list of rules and in the target
>
> The pages of a run show the name of the user who created the pipeline. The page of an object shows the **Owner** ID of your account. Copied text can carry the account ID in hidden links. Do not share an image or a copy of these pages.

> Do not press **Release change**, **Rerun**, **Start build** or **Retry build**, and do not upload to `source/`. Each of them can start new builds.

1. **The pipeline.** Go to **CodePipeline**, **Pipelines**, and choose `tier2-multi-stage-pipeline-pipeline`. The tab **Pipeline** shows the last run: Source and Build say `All actions succeeded.` and Test says `1 of 1 action failed.` That is the third source.
2. **Its runs.** Go to the tab **Executions**. Look for four rows. The newest is `Failed`, the two before it are `Succeeded`, and their **Trigger** is `CloudWatchEvent` with the name of the rule. The oldest is `Failed`, its **Trigger** is `CreatePipeline`, and it has no source revision.
3. **The first run.** Choose the **Execution ID** of the oldest row. Source failed, and Build and Test say `Didn't Run`. In deployment-01 the **Latest action execution message** was `The provided role does not have permissions to perform this action.` Yours can be another one (`docs/design-decisions.md`, decision 3).
4. **The Build project.** Go to **CodeBuild**, **Build projects**, and choose `tier2-multi-stage-pipeline-build`. A notice says that the project uses Amazon Linux 2 as the host operating system and recommends Amazon Linux 2023 (`docs/design-decisions.md`, decision 6). The tab **Build history** shows three builds, each `Succeeded`.
5. **The Test project.** Go back to **Build projects** and choose `tier2-multi-stage-pipeline-test`. The tab **Build history** shows three builds: number 3 is `Failed`, numbers 2 and 1 are `Succeeded`. The console shows a longer **Duration** than the sum of the phases in the evidence, probably because it counts the whole build.
6. **The log groups.** Go to **CloudWatch**, **Logs**, **Log Management**, tab **Log groups**, and type `/aws/codebuild/tier2` into the search box. Look for two groups with the **Retention** `1 week`.
7. **The source and its versions.** Go to **S3**, **General purpose buckets**, and choose the bucket whose name begins with `tier2-multi-stage-pipeline-`. It holds two folders. Open `source/`, choose `source.zip` and go to the tab **Versions**. Look for three versions. The one of the third source stands first and is marked `(Current version)`. In deployment-01 it had `157.0 B` and the other two `160.0 B`; the sizes of your zip files can be others.
8. **The artifacts.** Go back to the bucket, open `tier2-multi-stage-pi/` and then `build_outp/`. Look for three objects with names of their own, one for each run.
9. **The properties of the bucket.** Go to the bucket, tab **Properties**. Look for **Bucket Versioning** `Enabled`, under **User-defined tags (4)** for `ManagedBy` = `terraform`, `Name` = `tier2-multi-stage-pipeline-artifacts`, `Project` = `tier2-multi-stage-pipeline` and `Tier` = `tier2`, for **Encryption type** `Server-side encryption with Amazon S3 managed keys (SSE-S3)`, and for **Send notifications to Amazon EventBridge for all events in this bucket** `On`.
10. **Its permissions.** Go to the tab **Permissions**. Look for **Block all public access** `On`, and under **Bucket policy** for one statement with `Deny`, `s3:*` and `"aws:SecureTransport": "false"`.
11. **Its lifecycle rule.** Go to the tab **Management** and choose `expire-old-versions`. Look for **Status** `Enabled` and **Scope** `Entire bucket`. Under **Noncurrent versions actions** it says at `Day 30` that noncurrent versions are permanently deleted.
12. **The rule.** Go to **Amazon EventBridge**, **Event buses**, and choose `default` in the first table; the left menu has no entry for rules. In the tab **Rules** the row `tier2-multi-stage-pipeline-source-uploaded` is `Enabled`. Choose it. The tab **Event pattern** shows the bucket, the key and `Object Created`, and the tab **Targets** one target of the type `CodePipeline` with the role `tier2-multi-stage-pipeline-events-role`.

The three roles are checked by the commands above and have no console step here.

### Via Terraform Output

```bash
terraform output
```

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

## 9. Prove the Behavior

These checks show that the pipeline does its work, and not only that it exists. They read what the four runs left.

**B1: the first run.** Proves that the pipeline started a run by itself, that this run ended in the stage Source, and that it started no build. In deployment-01 this was read before the first upload. The commands below find the run by its trigger:

```bash
FIRST=$(aws codepipeline list-pipeline-executions --pipeline-name "$P-pipeline" --query "pipelineExecutionSummaries[?trigger.triggerType=='CreatePipeline'] | [0].pipelineExecutionId" --output text)
# run_steps <run ID>: the stages of a run, in order, with their result
run_steps() {
  aws codepipeline list-action-executions --pipeline-name "$P-pipeline" --filter pipelineExecutionId="$1" --query 'sort_by(actionExecutionDetails,&startTime)[].{Stage:stageName,Status:status,Result:output.executionResult.externalExecutionId,Error:output.executionResult.errorDetails.code,Artifact:output.outputArtifacts[0].s3location.key}' --output json
}
run_steps "$FIRST"
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 3 block B1 -->
```text
$ aws codepipeline list-pipeline-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --query 'pipelineExecutionSummaries[].{Run:pipelineExecutionId,Status:status,Trigger:trigger.triggerType}' --output json
[
    {
        "Run": "8c931a51-610c-4e27-81f7-46903a883665",
        "Status": "Failed",
        "Trigger": "CreatePipeline"
    }
]
$ aws codepipeline list-action-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --filter pipelineExecutionId=8c931a51-610c-4e27-81f7-46903a883665 --query 'sort_by(actionExecutionDetails,&startTime)[].{Stage:stageName,Status:status,Result:output.executionResult.externalExecutionId,Error:output.executionResult.errorDetails.code,Artifact:output.outputArtifacts[0].s3location.key}' --output json
[
    {
        "Stage": "Source",
        "Status": "Failed",
        "Result": null,
        "Error": "PermissionError",
        "Artifact": null
    }
]
$ aws codebuild list-builds-for-project --project-name tier2-multi-stage-pipeline-build --query ids --output json
[]
$ aws codebuild list-builds-for-project --project-name tier2-multi-stage-pipeline-test --query ids --output json
[]
read before any source was uploaded, so the bucket held no source object
result of B1: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

The error code is `PermissionError`. The same role read the source in the three later runs; the likely reason and what is not proven are in decision 3 of `docs/design-decisions.md`.

**B2: one upload, one run, three stages.** Proves that the upload started the run by the event, and that Source, Build and Test succeeded in this order:

```bash
aws codepipeline get-pipeline-execution --pipeline-name "$P-pipeline" --pipeline-execution-id "${RUNS[1]}" --query 'pipelineExecution.{Status:status,Trigger:trigger.triggerType,Revision:artifactRevisions[0].revisionId}' --output json
run_steps "${RUNS[1]}"
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 3 block B2 -->
```text
source-1.zip holds app.txt alone, with the first line version=1.0.0
$ aws s3api put-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key source/source.zip --body source-1.zip --query '{Version:VersionId}' --output json
{
    "Version": "5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4"
}
runs this upload started, counted until 60 seconds after the last one had ended: 1
$ aws codepipeline get-pipeline-execution --pipeline-name tier2-multi-stage-pipeline-pipeline --pipeline-execution-id 03ff908b-36c5-4212-bab3-b314adb3f74b --query 'pipelineExecution.{Run:pipelineExecutionId,Status:status,Trigger:trigger.triggerType,Revision:artifactRevisions[0].revisionId}' --output json
{
    "Run": "03ff908b-36c5-4212-bab3-b314adb3f74b",
    "Status": "Succeeded",
    "Trigger": "CloudWatchEvent",
    "Revision": "5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4"
}
from its start to its end the run took 1.1 minutes
$ aws codepipeline list-action-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --filter pipelineExecutionId=03ff908b-36c5-4212-bab3-b314adb3f74b --query 'sort_by(actionExecutionDetails,&startTime)[].{Stage:stageName,Status:status,Result:output.executionResult.externalExecutionId,Error:output.executionResult.errorDetails.code,Artifact:output.outputArtifacts[0].s3location.key}' --output json
[
    {
        "Stage": "Source",
        "Status": "Succeeded",
        "Result": "5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4",
        "Error": null,
        "Artifact": "tier2-multi-stage-pi/source_out/LQtFfVy.zip"
    },
    {
        "Stage": "Build",
        "Status": "Succeeded",
        "Result": "tier2-multi-stage-pipeline-build:7e08795a-755d-4e14-9493-0bdbdd825a7e",
        "Error": null,
        "Artifact": "tier2-multi-stage-pi/build_outp/WTh9pVO"
    },
    {
        "Stage": "Test",
        "Status": "Succeeded",
        "Result": "tier2-multi-stage-pipeline-test:a08604ef-2611-4f9e-abb5-77d1a34da8fa",
        "Error": null,
        "Artifact": null
    }
]
$ aws codebuild batch-get-builds --ids tier2-multi-stage-pipeline-build:7e08795a-755d-4e14-9493-0bdbdd825a7e tier2-multi-stage-pipeline-test:a08604ef-2611-4f9e-abb5-77d1a34da8fa --query "builds[].{Build:id,Number:buildNumber,Status:buildStatus,Seconds:sum(phases[?durationInSeconds].durationInSeconds),FailedPhases:phases[?phaseStatus=='FAILED'].[phaseType,contexts[0].statusCode]}" --output json
[
    {
        "Build": "tier2-multi-stage-pipeline-build:7e08795a-755d-4e14-9493-0bdbdd825a7e",
        "Number": 1,
        "Status": "SUCCEEDED",
        "Seconds": 4,
        "FailedPhases": []
    },
    {
        "Build": "tier2-multi-stage-pipeline-test:a08604ef-2611-4f9e-abb5-77d1a34da8fa",
        "Number": 1,
        "Status": "SUCCEEDED",
        "Seconds": 5,
        "FailedPhases": []
    }
]
result of B2: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

**B3: the artifact names its source.** Proves that the artifact was made from the uploaded file and holds its version ID. `source_version` must equal the version ID of the upload, and the last command must say that the two files do not differ:

```bash
# artifact_of <number>: downloads the artifact of a run
artifact_of() {
  local key
  key=$(aws codepipeline list-action-executions --pipeline-name "$P-pipeline" --filter pipelineExecutionId="${RUNS[$1]}" --query "actionExecutionDetails[?stageName=='Build'] | [0].output.outputArtifacts[0].s3location.key" --output text)
  aws s3api get-object --bucket "$BUCKET" --key "$key" "$WORK/artifact-$1.zip" --query ContentLength --output text
}
artifact_of 1
unzip -p "$WORK/artifact-1.zip" dist/version.txt
echo "version ID of the upload: ${VERSIONS[1]}"
cmp <(unzip -p "$WORK/artifact-1.zip" dist/app.txt) <(unzip -p "$WORK/source-1.zip" app.txt) && echo "the two files do not differ"
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 3 block B3 -->
```text
$ aws s3api get-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key tier2-multi-stage-pi/build_outp/WTh9pVO artifact-1.zip --query '{Size:ContentLength}' --output json
{
    "Size": 653
}
files in it: dist/app.txt, dist/app.txt.sha256, dist/version.txt
dist/version.txt: app_version=1.0.0
dist/version.txt: source_version=5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4
app.txt in the artifact is the file of the source, by SHA-256: yes
the source revision CodePipeline names for the run is the version ID S3 gave the uploaded object: yes
result of B3: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

**B4: a second version beside the first.** Proves that a new source gives a new version, a new run and a new artifact, and that the first source and the first artifact can still be read:

```bash
artifact_of 2
unzip -p "$WORK/artifact-2.zip" dist/version.txt
aws s3api get-object --bucket "$BUCKET" --key "$KEY" --version-id "${VERSIONS[1]}" "$WORK/source-1-again.zip" --query VersionId --output text
cmp "$WORK/source-1.zip" "$WORK/source-1-again.zip" && echo "the first source is unchanged"
aws s3api list-object-versions --bucket "$BUCKET" --prefix "$KEY" --query 'Versions[].{Version:VersionId,Latest:IsLatest,Size:Size}' --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 3 block B4 -->
```text
source-2.zip holds app.txt alone, with the first line version=1.1.0
$ aws s3api put-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key source/source.zip --body source-2.zip --query '{Version:VersionId}' --output json
{
    "Version": "V7bATpIuFOyQW_rVg5Klk4x7bV1prXdd"
}
runs this upload started, counted until 60 seconds after the last one had ended: 1
$ aws codepipeline get-pipeline-execution --pipeline-name tier2-multi-stage-pipeline-pipeline --pipeline-execution-id c5751db1-e4b6-4fc7-bbaa-79389d698381 --query 'pipelineExecution.{Run:pipelineExecutionId,Status:status,Trigger:trigger.triggerType,Revision:artifactRevisions[0].revisionId}' --output json
{
    "Run": "c5751db1-e4b6-4fc7-bbaa-79389d698381",
    "Status": "Succeeded",
    "Trigger": "CloudWatchEvent",
    "Revision": "V7bATpIuFOyQW_rVg5Klk4x7bV1prXdd"
}
from its start to its end the run took 1.1 minutes
$ aws codepipeline list-action-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --filter pipelineExecutionId=c5751db1-e4b6-4fc7-bbaa-79389d698381 --query 'sort_by(actionExecutionDetails,&startTime)[].{Stage:stageName,Status:status,Result:output.executionResult.externalExecutionId,Error:output.executionResult.errorDetails.code,Artifact:output.outputArtifacts[0].s3location.key}' --output json
[
    {
        "Stage": "Source",
        "Status": "Succeeded",
        "Result": "V7bATpIuFOyQW_rVg5Klk4x7bV1prXdd",
        "Error": null,
        "Artifact": "tier2-multi-stage-pi/source_out/eN45YDf.zip"
    },
    {
        "Stage": "Build",
        "Status": "Succeeded",
        "Result": "tier2-multi-stage-pipeline-build:daa59ce0-b13b-40d0-b9b5-c6647da8695b",
        "Error": null,
        "Artifact": "tier2-multi-stage-pi/build_outp/DiNCLSh"
    },
    {
        "Stage": "Test",
        "Status": "Succeeded",
        "Result": "tier2-multi-stage-pipeline-test:5a0d19b4-d389-4ea9-8f48-1cae670509b5",
        "Error": null,
        "Artifact": null
    }
]
$ aws codebuild batch-get-builds --ids tier2-multi-stage-pipeline-build:daa59ce0-b13b-40d0-b9b5-c6647da8695b tier2-multi-stage-pipeline-test:5a0d19b4-d389-4ea9-8f48-1cae670509b5 --query "builds[].{Build:id,Number:buildNumber,Status:buildStatus,Seconds:sum(phases[?durationInSeconds].durationInSeconds),FailedPhases:phases[?phaseStatus=='FAILED'].[phaseType,contexts[0].statusCode]}" --output json
[
    {
        "Build": "tier2-multi-stage-pipeline-build:daa59ce0-b13b-40d0-b9b5-c6647da8695b",
        "Number": 2,
        "Status": "SUCCEEDED",
        "Seconds": 6,
        "FailedPhases": []
    },
    {
        "Build": "tier2-multi-stage-pipeline-test:5a0d19b4-d389-4ea9-8f48-1cae670509b5",
        "Number": 2,
        "Status": "SUCCEEDED",
        "Seconds": 4,
        "FailedPhases": []
    }
]
$ aws s3api get-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key tier2-multi-stage-pi/build_outp/DiNCLSh artifact-2.zip --query '{Size:ContentLength}' --output json
{
    "Size": 653
}
files in it: dist/app.txt, dist/app.txt.sha256, dist/version.txt
dist/version.txt: app_version=1.1.0
dist/version.txt: source_version=V7bATpIuFOyQW_rVg5Klk4x7bV1prXdd
app.txt in the artifact is the file of the source, by SHA-256: yes
$ aws s3api get-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key tier2-multi-stage-pi/build_outp/WTh9pVO artifact-1-again.zip --query '{Size:ContentLength}' --output json
{
    "Size": 653
}
files in it: dist/app.txt, dist/app.txt.sha256, dist/version.txt
dist/version.txt: app_version=1.0.0
dist/version.txt: source_version=5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4
app.txt in the artifact is the file of the source, by SHA-256: yes
$ aws s3api get-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key source/source.zip --version-id 5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4 source-1-again.zip --query '{Version:VersionId,Size:ContentLength}' --output json
{
    "Version": "5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4",
    "Size": 160
}
the first source, read again by its version ID, is the file that was uploaded, by SHA-256: yes
$ aws s3api list-object-versions --bucket tier2-multi-stage-pipeline-5fb9d6b4 --prefix source/source.zip --query 'Versions[].{Version:VersionId,Latest:IsLatest,Size:Size}' --output json
[
    {
        "Version": "Ls0oqWhL7su8241Uv0ZW86q7t45kzV76",
        "Latest": true,
        "Size": 157
    },
    {
        "Version": "V7bATpIuFOyQW_rVg5Klk4x7bV1prXdd",
        "Latest": false,
        "Size": 160
    },
    {
        "Version": "5NPTQFnLwuhKZKwFWlgRyqGVzsiVcn.4",
        "Latest": false,
        "Size": 160
    }
]
$ aws s3api list-object-versions --bucket tier2-multi-stage-pipeline-5fb9d6b4 --query 'Versions[?IsLatest==`false`].Key' --output json
[
    "source/source.zip",
    "source/source.zip"
]
read after the last upload. Objects that have a noncurrent version: source/source.zip. The lifecycle rule removes noncurrent versions only, so an artifact that has no noncurrent version stays until the bucket is destroyed
result of B4: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 3, block B4.*
<!-- /evidence -->

**B5: a source that must not pass.** Proves that Test can stop a run. Build made an artifact out of the wrong source, and Test refused it:

```bash
run_steps "${RUNS[3]}"
artifact_of 3
unzip -p "$WORK/artifact-3.zip" dist/version.txt
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 3 block B5 -->
```text
source-3.zip holds app.txt alone, with the first line version=one
$ aws s3api put-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key source/source.zip --body source-3.zip --query '{Version:VersionId}' --output json
{
    "Version": "Ls0oqWhL7su8241Uv0ZW86q7t45kzV76"
}
runs this upload started, counted until 60 seconds after the last one had ended: 1
$ aws codepipeline get-pipeline-execution --pipeline-name tier2-multi-stage-pipeline-pipeline --pipeline-execution-id e1986828-b3db-4954-bbb4-907d853b23fc --query 'pipelineExecution.{Run:pipelineExecutionId,Status:status,Trigger:trigger.triggerType,Revision:artifactRevisions[0].revisionId}' --output json
{
    "Run": "e1986828-b3db-4954-bbb4-907d853b23fc",
    "Status": "Failed",
    "Trigger": "CloudWatchEvent",
    "Revision": "Ls0oqWhL7su8241Uv0ZW86q7t45kzV76"
}
from its start to its end the run took 1.1 minutes
$ aws codepipeline list-action-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --filter pipelineExecutionId=e1986828-b3db-4954-bbb4-907d853b23fc --query 'sort_by(actionExecutionDetails,&startTime)[].{Stage:stageName,Status:status,Result:output.executionResult.externalExecutionId,Error:output.executionResult.errorDetails.code,Artifact:output.outputArtifacts[0].s3location.key}' --output json
[
    {
        "Stage": "Source",
        "Status": "Succeeded",
        "Result": "Ls0oqWhL7su8241Uv0ZW86q7t45kzV76",
        "Error": null,
        "Artifact": "tier2-multi-stage-pi/source_out/KxvHgqw.zip"
    },
    {
        "Stage": "Build",
        "Status": "Succeeded",
        "Result": "tier2-multi-stage-pipeline-build:33928ebc-f30f-47cb-b7ad-f3eb3969b436",
        "Error": null,
        "Artifact": "tier2-multi-stage-pi/build_outp/I7BgWsb"
    },
    {
        "Stage": "Test",
        "Status": "Failed",
        "Result": "tier2-multi-stage-pipeline-test:6c2c6efa-d22f-4ae5-b227-7c767fabea44",
        "Error": "JobFailed",
        "Artifact": null
    }
]
$ aws codebuild batch-get-builds --ids tier2-multi-stage-pipeline-build:33928ebc-f30f-47cb-b7ad-f3eb3969b436 tier2-multi-stage-pipeline-test:6c2c6efa-d22f-4ae5-b227-7c767fabea44 --query "builds[].{Build:id,Number:buildNumber,Status:buildStatus,Seconds:sum(phases[?durationInSeconds].durationInSeconds),FailedPhases:phases[?phaseStatus=='FAILED'].[phaseType,contexts[0].statusCode]}" --output json
[
    {
        "Build": "tier2-multi-stage-pipeline-build:33928ebc-f30f-47cb-b7ad-f3eb3969b436",
        "Number": 3,
        "Status": "SUCCEEDED",
        "Seconds": 4,
        "FailedPhases": []
    },
    {
        "Build": "tier2-multi-stage-pipeline-test:6c2c6efa-d22f-4ae5-b227-7c767fabea44",
        "Number": 3,
        "Status": "FAILED",
        "Seconds": 5,
        "FailedPhases": [
            [
                "BUILD",
                "COMMAND_EXECUTION_ERROR"
            ]
        ]
    }
]
$ aws s3api get-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key tier2-multi-stage-pi/build_outp/I7BgWsb artifact-3.zip --query '{Size:ContentLength}' --output json
{
    "Size": 649
}
files in it: dist/app.txt, dist/app.txt.sha256, dist/version.txt
dist/version.txt: app_version=one
dist/version.txt: source_version=Ls0oqWhL7su8241Uv0ZW86q7t45kzV76
app.txt in the artifact is the file of the source, by SHA-256: yes
result of B5: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 3, block B5.*
<!-- /evidence -->

**B6: who is refused.** Proves that a request without credentials gets nothing, and that the policy of the bucket refuses plain HTTP. The second part is a simulation. **Do not send a signed request over plain HTTP to try it: the ID of your access key would cross the network in the open.** In deployment-01 the caller was an IAM user:

```bash
aws s3api head-object --bucket "$BUCKET" --key "$KEY" --no-sign-request
aws s3api list-objects-v2 --bucket "$BUCKET" --no-sign-request
ALLOW='{"Version": "2012-10-17", "Statement": [{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::'$BUCKET'/*"}]}'
POLICY=$(aws s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text)
CALLER=$(aws sts get-caller-identity --query Arn --output text)
for HTTPS in false true; do
  aws iam simulate-custom-policy --policy-input-list "$ALLOW" --resource-policy "$POLICY" --resource-arns "arn:aws:s3:::$BUCKET/$KEY" --action-names s3:GetObject --caller-arn "$CALLER" --context-entries "ContextKeyName=aws:SecureTransport,ContextKeyValues=$HTTPS,ContextKeyType=boolean" --query 'EvaluationResults[].{Action:EvalActionName,Decision:EvalDecision}' --output json
done
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 3 block B6 -->
```text
a request without credentials, over HTTPS:
$ aws s3api head-object --bucket tier2-multi-stage-pipeline-5fb9d6b4 --key source/source.zip --no-sign-request
refused, with the error code 403
$ aws s3api list-objects-v2 --bucket tier2-multi-stage-pipeline-5fb9d6b4 --no-sign-request
refused, with the error code AccessDenied
plain HTTP, a simulation by the IAM policy simulator with the real policy of the bucket. No signed request was sent over plain HTTP, because it would show the access key ID on the network:
$ aws iam simulate-custom-policy --policy-input-list '{"Version": "2012-10-17", "Statement": [{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*"}]}' --resource-policy '{"Version":"2012-10-17","Statement":[{"Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*","arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}' --resource-arns arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/source/source.zip --action-names s3:GetObject --caller-arn arn:aws:iam::<AWS_ACCOUNT_ID>:user/<REDACTED_USER> --context-entries ContextKeyName=aws:SecureTransport,ContextKeyValues=false,ContextKeyType=boolean --query 'EvaluationResults[].{Action:EvalActionName,Decision:EvalDecision}' --output json
[
    {
        "Action": "s3:GetObject",
        "Decision": "explicitDeny"
    }
]
$ aws iam simulate-custom-policy --policy-input-list '{"Version": "2012-10-17", "Statement": [{"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*"}]}' --resource-policy '{"Version":"2012-10-17","Statement":[{"Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/*","arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}' --resource-arns arn:aws:s3:::tier2-multi-stage-pipeline-5fb9d6b4/source/source.zip --action-names s3:GetObject --caller-arn arn:aws:iam::<AWS_ACCOUNT_ID>:user/<REDACTED_USER> --context-entries ContextKeyName=aws:SecureTransport,ContextKeyValues=true,ContextKeyType=boolean --query 'EvaluationResults[].{Action:EvalActionName,Decision:EvalDecision}' --output json
[
    {
        "Action": "s3:GetObject",
        "Decision": "allowed"
    }
]
aws:SecureTransport is false for a request over plain HTTP and true for one over HTTPS
result of B6: PASS
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 3, block B6.*
<!-- /evidence -->

The simulator does not call Amazon S3. It says what the policies decide ([IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)).

---

## 10. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see the 21 resources, and the policy documents the code builds with `data.` in front. There is no line for a source or an artifact, because Terraform did not make them. The 21 the state held in deployment-01, read directly after the apply, are in the output of step 6; the list read directly before the destroy is in the output of step 11.

---

## 11. Destroy the Infrastructure

Deletes the pipeline, the builds, the logs, the roles, the rule and the bucket. **The bucket goes with every version of every source and every artifact, and nobody can restore them** (`docs/design-decisions.md`, decision 10). Copy what you want to keep first. Count what is in it, then destroy:

```bash
aws s3api list-object-versions --bucket "$BUCKET" --query 'length(Versions)' --output text
terraform destroy
```

Expected output of the destroy:

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the command of this block after one typed yes given to the script
$ terraform destroy -input=false -no-color -auto-approve
Destroy complete! Resources: 21 destroyed.
resource addresses in the state directly before the destroy, 21, from terraform state list; the data sources are left out:
  aws_cloudwatch_event_rule.source_uploaded
  aws_cloudwatch_event_target.pipeline
  aws_cloudwatch_log_group.build
  aws_cloudwatch_log_group.test
  aws_codebuild_project.build
  aws_codebuild_project.test
  aws_codepipeline.main
  aws_iam_role.codebuild
  aws_iam_role.events
  aws_iam_role.pipeline
  aws_iam_role_policy.codebuild
  aws_iam_role_policy.events
  aws_iam_role_policy.pipeline
  aws_s3_bucket.artifacts
  aws_s3_bucket_lifecycle_configuration.artifacts
  aws_s3_bucket_notification.artifacts
  aws_s3_bucket_policy.artifacts
  aws_s3_bucket_public_access_block.artifacts
  aws_s3_bucket_server_side_encryption_configuration.artifacts
  aws_s3_bucket_versioning.artifacts
  random_id.bucket_suffix
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and nothing of this project's names was found in the account
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. The first command must end with `PipelineNotFoundException`, the second must return the two names under `projectsNotFound`, each role must end with `NoSuchEntity`, and each of the others must return an empty list, `[]`:

```bash
aws codepipeline get-pipeline --name "$P-pipeline" --query pipeline.name --output text
aws codebuild batch-get-projects --names "$P-build" "$P-test" --query projectsNotFound --output json
aws logs describe-log-groups --log-group-name-prefix "/aws/codebuild/$P" --query 'logGroups[].logGroupName' --output json
for ROLE in codebuild pipeline events; do aws iam get-role --role-name "$P-$ROLE-role" --query Role.RoleName --output text; done
aws events list-rules --name-prefix "$P" --query 'Rules[].Name' --output json
aws s3api list-buckets --query "Buckets[?starts_with(Name, '$P')].Name" --output json
```

<!-- evidence: multi-stage-pipeline-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy
the pipeline tier2-multi-stage-pipeline-pipeline: absent
the CodeBuild project tier2-multi-stage-pipeline-build: absent
the CodeBuild project tier2-multi-stage-pipeline-test: absent
a log group whose name begins with /aws/codebuild/tier2-multi-stage-pipeline: absent
a log group whose name begins with /aws/codepipeline/tier2-multi-stage-pipeline: absent
the role tier2-multi-stage-pipeline-codebuild-role: absent
the role tier2-multi-stage-pipeline-pipeline-role: absent
the role tier2-multi-stage-pipeline-events-role: absent
the rule tier2-multi-stage-pipeline-source-uploaded: absent
the bucket tier2-multi-stage-pipeline-5fb9d6b4: absent
any bucket whose name begins with tier2-multi-stage-pipeline: absent
any resource of us-east-1 with the tag Project = tier2-multi-stage-pipeline: absent
an instance or a network interface in the default VPC, which stays, vpc-051cf3bacc1eff110: absent
the local state lists no resource: yes
stays, because it is no resource of this project: the managed key aws/s3 of AWS, and the default VPC
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent at the first read and were read again: none
result of the cleanup: PASS, nothing of this deployment is left running
```
*Source: `docs/evidence/multi-stage-pipeline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

**Cost control:** this deployment was planned with rates read from the AWS Price List service for `us-east-1` before the apply: USD 0.005 per build minute on this size, USD 0.023 per GB-month in the bucket, USD 0.005 per 1,000 writes and USD 0.004 per 10,000 reads, and USD 0.50 per GB of logs. AWS rounds each build up to the next minute ([AWS CodeBuild pricing](https://aws.amazon.com/codebuild/pricing/)). No build of this guide lasted a minute, so a run costs two minutes, USD 0.01, and the three uploads cost six, USD 0.03. The pipeline itself costs nothing in its first 30 days, and after that USD 1.00 per month for each month in which at least one change runs through it ([AWS CodePipeline pricing](https://aws.amazon.com/codepipeline/pricing/)). A build that hangs is stopped after 60 minutes, because the code sets no other limit ([aws_codebuild_project](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/codebuild_project)), and would cost USD 0.30. Requests to AWS KMS for the artifacts are not in these figures. Rates change, so read them again before you rely on them.

---

## Optional: Another Region, Name, Key or Retention

All variables can be overridden with the `-var` flag:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var="project_name=tier2-multi-stage-pipeline-dev" \
  -var="log_retention_days=14" \
  -out=multi-stage-pipeline-dev.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
aws_region              = "us-west-2"
project_name            = "tier2-multi-stage-pipeline-dev"
source_object_key       = "incoming/source.zip"
artifact_retention_days = 60
log_retention_days      = 14
```

The apply takes the plan file and no `-var`; give the same values to `terraform destroy` again. Set `AWS_REGION` to the same Region for the AWS CLI, and `P` in step 7 to the new name. Keep the name short: the bucket takes it with nine more characters, and a bucket name has at most 63 ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)).
