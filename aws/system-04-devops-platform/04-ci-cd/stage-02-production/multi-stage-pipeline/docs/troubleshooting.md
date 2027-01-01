# Troubleshooting: Multi-Stage Pipeline

Sections 1 to 7 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### Terraform is older than `versions.tf` allows

**Source:** [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform)

**Symptom:** Terraform prints an error about the required version and exits without taking any action. The page gives no fixed message, so none is shown.

**Cause:** the installed Terraform does not meet `required_version = ">= 1.5.0"` in `versions.tf`.

**Fix:**
```bash
terraform version
```
Install Terraform 1.5.0 or later, then run `terraform init -lockfile=readonly` again. Do not lower the constraint.

---

### A provider does not match the lock file

**Source:** [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init), [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)

**Symptom:** `terraform init -lockfile=readonly` stops with an error. The official pages give no fixed message for this case, so none is shown.

**Cause:** with `-lockfile=readonly`, Terraform does not change `.terraform.lock.hcl` and checks what it installs against the checksums recorded there. If none of them matches, it returns an error.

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

## 2. Creating the Resources

### `BucketAlreadyExists`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)

**Symptom:**

```
BucketAlreadyExists
```

**Cause:** the name is taken. A bucket name is unique across accounts, and for a bucket you own yourself the page has a code of its own, `BucketAlreadyOwnedByYou`. The eight random characters make this unlikely here, but not impossible.

**Fix:** let Terraform make new characters. The only thing the plan may destroy is the random ID, which it replaces. It also creates everything the failed apply did not make, which is the bucket and what depends on it:
```bash
terraform plan -replace=random_id.bucket_suffix -out=multi-stage-pipeline-deployment-01.tfplan
```

---

### `ResourceAlreadyExistsException` for a log group

**Source:** [CreateLogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogGroup.html), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:**

```
ResourceAlreadyExistsException
```

**Cause:** a log group of this name is already in the Region. CodeBuild may have made it for an older project of the same name whose role could create groups.

**Fix:** see what it holds, then take it into the state, and apply again:
```bash
aws logs describe-log-groups --log-group-name-prefix /aws/codebuild/tier2-multi-stage-pipeline --query 'logGroups[].[logGroupName,storedBytes,retentionInDays]' --output json
```
```hcl
import {
  to = aws_cloudwatch_log_group.build
  id = "/aws/codebuild/tier2-multi-stage-pipeline-build"
}
```

---

### CodeBuild may not assume its role

**Source:** [Troubleshooting AWS CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/troubleshooting.html)

**Symptom:** creating a project ends with this message, followed by the ARN of the role:

```
CodeBuild is not authorized to perform: sts:AssumeRole
```

**Cause:** the page names three: AWS STS is off in the Region, the role does not exist or does not trust CodeBuild, or its name is written in another case.

**Fix:** read who may assume the role. It must be `codebuild.amazonaws.com`, as `main.tf` has it:
```bash
aws iam get-role --role-name tier2-multi-stage-pipeline-codebuild-role --query Role.AssumeRolePolicyDocument.Statement --output json
```

---

## 3. Starting the Pipeline

### An upload starts no run

**Source:** [Enabling Amazon EventBridge](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-event-notifications-eventbridge.html), [Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)

**Symptom:** the object is in the bucket, and the list of runs does not change. There is no error message.

**Cause:** after EventBridge is switched on for a bucket, it takes around five minutes until it works, and a new rule needs a short time as well. Or the key is not the one the rule names, or the bucket does not send its events.

**Fix:** compare the key with the rule and look at the setting of the bucket. Then upload again:
```bash
aws events describe-rule --name tier2-multi-stage-pipeline-source-uploaded --query '[State,EventPattern]' --output json
aws s3api get-bucket-notification-configuration --bucket "$(terraform output -raw artifact_bucket_name)" --output json
```

---

### One upload starts two runs

**Source:** [Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html), [Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)

**Symptom:** the list of runs shows two with the same source revision. There is no error message.

**Cause:** the pipeline polls and is started by the event as well. That happens when `PollForSourceChanges` is removed from `main.tf`, because its default is to poll. In rare cases EventBridge itself runs a rule twice for one event.

**Fix:** read the triggers. `PollForSourceChanges` beside `CloudWatchEvent` means the first cause; then set the value to `"false"` again:
```bash
aws codepipeline list-pipeline-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --query 'pipelineExecutionSummaries[].[pipelineExecutionId,trigger.triggerType]' --output json
```

---

### The runs do not stop

**Source:** [Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)

**Symptom:** each run is followed by another one, and nobody uploads anything. There is no error message, and each run costs two builds.

**Cause:** the rule matches what the pipeline writes into the bucket. In this code it happens only after the key is taken out of the pattern in `main.tf` (`docs/design-decisions.md`, decision 2).

**Fix:** switch the rule off at once, then put the key back and apply. The apply switches the rule on again:
```bash
aws events disable-rule --name tier2-multi-stage-pipeline-source-uploaded
aws events describe-rule --name tier2-multi-stage-pipeline-source-uploaded --query EventPattern --output text
```

---

## 4. The Stage Source

### The object with the key does not exist

**Source:** [AWS knowledge center: CodePipeline and a bucket in another account](https://aws.amazon.com/premiumsupport/knowledge-center/codepipeline-artifacts-s3-canned-acl)

**Symptom:** the page shows this message, with the key of its example:

```
The object with key 'sample-website.zip' does not exist.
```

**Cause:** the pipeline ran and no source was uploaded. With this project the key would be `source/source.zip`. In deployment-01 the first run had no source either, and it failed with another error: see Issues Faced During Implementation.

**Fix:** upload a source, as in step 7 of `docs/setup-guide.md`, and see whether it is there:
```bash
aws s3api list-object-versions --bucket "$(terraform output -raw artifact_bucket_name)" --prefix source/source.zip --query 'Versions[].[VersionId,IsLatest]' --output json
```

---

### `NoSuchKey` right after the first upload

**Source:** [Enabling versioning on buckets](https://docs.aws.amazon.com/AmazonS3/latest/userguide/manage-versioning-examples.html)

**Symptom:**

```
NoSuchKey
```

**Cause:** after versioning is switched on for the first time, it can take up to 15 minutes until it is in effect everywhere, and reads of new objects can fail in that time.

**Fix:** wait 15 minutes after the apply before the first upload. If it has happened, wait, and upload the source again:
```bash
aws s3api get-bucket-versioning --bucket "$(terraform output -raw artifact_bucket_name)" --query Status --output text
```

---

## 5. The Stages Build and Test

### A command fails and the rest is skipped

**Source:** [Build specification reference for CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/build-spec-ref.html)

**Symptom:** the stage fails. The page gives no fixed message, so none is shown.

**Cause:** a command of the phase ended with an error, and CodeBuild does not run the commands after it. In Build that is an `app.txt` that is missing or empty. In Test it is a check that does not hold: the checksum, the form of the version, or two different versions.

**Fix:** find the phase and its code, then look at the first line of the source that was uploaded. It must be `version=` and three numbers with dots:
```bash
aws codebuild list-builds-for-project --project-name tier2-multi-stage-pipeline-test --query 'ids[0]' --output text
aws codebuild batch-get-builds --ids <build-id> --query "builds[].phases[?phaseStatus=='FAILED'].[phaseType,contexts[0].statusCode]" --output json
```

---

### A later command does not know what an earlier one set

**Source:** [Troubleshooting AWS CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/troubleshooting.html), [Build specification reference for CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/build-spec-ref.html)

**Symptom:** a variable is empty, or a change of the folder is forgotten. There is no fixed message.

**Cause:** with `version: 0.1` every command gets a shell of its own. Both buildspecs in `main.tf` say `version: 0.2`, where all commands share one. The variable `APP_VERSION` of Build needs that.

**Fix:** keep the version line when you change a buildspec, and check it:
```bash
aws codebuild batch-get-projects --names tier2-multi-stage-pipeline-build tier2-multi-stage-pipeline-test --query 'projects[].source.buildspec' --output text | grep -c 'version: 0.2'
```

---

### A build does not start

**Source:** [Troubleshooting AWS CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/troubleshooting.html)

**Symptom:**

```
Build failed to start
```

**Cause:** the number of builds that may run at the same time is reached. The remedy of the page is to wait or to raise the limit of the project. The projects in `main.tf` set no such limit, so here the quota of the account for this size comes into question ([Quotas for AWS CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/limits.html)).

**Fix:** see what the account allows on this size, then wait for other builds or ask for a higher quota:
```bash
aws service-quotas list-service-quotas --service-code codebuild --query "Quotas[?contains(QuotaName, 'Linux/Small')].[QuotaName,Value]" --output json
```

---

### The artifacts cannot be uploaded

**Source:** [Troubleshooting AWS CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/troubleshooting.html), [Troubleshooting CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/troubleshooting.html)

**Symptom:**

```
Failed to upload artifacts: Invalid arn
```

**Cause:** the bucket is in another Region than the build. Here both come from `aws_region`, so it takes a change of the code.

**Fix:** compare the Region of the bucket with the one of the pipeline. An empty answer or `None` means `us-east-1`:
```bash
aws s3api get-bucket-location --bucket "$(terraform output -raw artifact_bucket_name)" --query LocationConstraint --output text
```

---

## 6. Access to the Bucket

### `AccessDenied` for a request that should be allowed

**Source:** [Troubleshoot access denied (403 Forbidden) errors in Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/troubleshoot-403-errors.html), [Security best practices for Amazon S3](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)

**Symptom:**

```
AccessDenied
```

**Cause:** the identity has no permission, or the request came over plain HTTP. The policy of the bucket refuses plain HTTP to everybody, whatever permission they have (`docs/design-decisions.md`, decision 10).

**Fix:** use HTTPS, which the AWS CLI does unless an endpoint with `http://` is configured. Then read the policy:
```bash
aws configure get endpoint_url
aws s3api get-bucket-policy --bucket "$(terraform output -raw artifact_bucket_name)" --query Policy --output text
```

---

## 7. State and Destroy

### The state is locked

**Source:** [State: Locking](https://developer.hashicorp.com/terraform/language/state/locking)

**Symptom:** Terraform refuses to work on the state and names a lock. The page gives no fixed message, so none is shown.

**Cause:** another Terraform command works on the same state, or one was ended from outside and left its lock.

**Fix:** see whether another command still runs. Only if none does, remove the lock with the ID from the message:
```bash
ps -eo pid,etime,args | grep '[t]erraform'
terraform force-unlock <lock-id>
```

---

### A resource exists and the state does not list it

**Source:** [Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:** a plan wants to create something that is already there. There is no error message until the apply.

**Cause:** the state file was lost, or an apply was ended from outside while AWS was making the resource. Terraform knows only what its state maps to the code.

**Fix:** find what is there by name, import it, then plan again. For the pipeline:
```bash
aws codepipeline list-pipelines --query "pipelines[?starts_with(name, 'tier2-multi-stage-pipeline')].name" --output json
```
```hcl
import {
  to = aws_codepipeline.main
  id = "tier2-multi-stage-pipeline-pipeline"
}
```

---

### `BucketNotEmpty`

**Source:** [Error](https://docs.aws.amazon.com/AmazonS3/latest/API/API_Error.html), [aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)

**Symptom:**

```
BucketNotEmpty
```

**Cause:** the bucket still holds objects or versions, and `force_destroy` is not in effect. That is the case after it was set to `false` in `main.tf`, or when it was set to `true` and not yet applied.

**Fix:** decide first whether what is in the bucket may go. Then apply the setting, and destroy after that:
```bash
aws s3api list-object-versions --bucket "$(terraform output -raw artifact_bucket_name)" --query 'Versions[].[Key,VersionId]' --output json
terraform apply
terraform destroy
```

---

## Issues Faced During Implementation
*This section documents real issues encountered while building this
module as a personal reference.*

Five of the six were found in the earlier code before the deployment, and the first one in the deployment itself. The console view of the resources is in step 8 of `docs/setup-guide.md`, Via AWS Console.

---

### The first run failed with a permission error, and a missing object was expected

**Symptom:** the run that the pipeline started by itself ended in the stage Source with the error code `PermissionError` (evidence section 3, block B1). The console gave this message (`docs/setup-guide.md`, step 8):

```
The provided role does not have permissions to perform this action.
```

**Cause:** not proven. The bucket was empty, so the run could not succeed in any case, but the message names the role. The role and its policy were made moments before the pipeline, and changes in IAM take time until they are visible everywhere ([Troubleshoot IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot.html)). That the same role read the source in three later runs, without a change, speaks for it (evidence section 2, block I8).

**Fix:** none was needed: the three later runs read the source. To see the error of a first run:

```bash
aws codepipeline list-action-executions --pipeline-name tier2-multi-stage-pipeline-pipeline --query "actionExecutionDetails[?status=='Failed'].[stageName,output.executionResult.errorDetails.code]" --output json
```

---

### The Test stage could not fail

**Symptom:** the Test project printed one file and then the words `All tests passed`. It failed only when that file was missing.

**Cause:** why it was left so is not on record. A stage that says yes looks finished.

**Fix:** Test now checks the checksum, the form of the version, and that two files agree (`docs/design-decisions.md`, decision 4). That it can say no was shown with a source made for it (evidence section 3, block B5).

```bash
aws codebuild batch-get-projects --names tier2-multi-stage-pipeline-test --query 'projects[0].source.buildspec' --output text
```

---

### The artifact had nothing of the source in it

**Symptom:** Build wrote the fixed text `app-v1.0.0` and the source version into a file. It did not read the source, so two different sources gave the same application version.

**Cause:** why it was built so is not on record. The source had no version line that Build could have read.

**Fix:** `source-sample/app.txt` now begins with a version line, and Build copies the file, its checksum and both versions into the artifact (`docs/design-decisions.md`, decisions 4 and 5). In deployment-01 two sources gave two versions (evidence section 3, block B4).

```bash
head -n 1 source-sample/app.txt
```

---

### The pipeline polled for changes

**Symptom:** the Source stage had `PollForSourceChanges` set to `"true"`, and nothing else could start the pipeline but a person.

**Cause:** why this was chosen is not on record.

**Fix:** an event starts the pipeline now, and the polling is off (`docs/design-decisions.md`, decision 1). In deployment-01 it read back as `false` (evidence section 2, block I1).

```bash
aws codepipeline get-pipeline --name tier2-multi-stage-pipeline-pipeline --query 'pipeline.stages[0].actions[0].configuration.PollForSourceChanges' --output text
```

---

### Two log groups were left behind

**Symptom:** the account still held the log groups of the two CodeBuild projects, although the projects were gone.

**Cause:** the earlier code did not declare them, and its role could create log groups. Groups that CodeBuild makes by itself are unknown to Terraform, so no destroy removes them. That these two came about in this way is likely and not on record.

**Fix:** they were removed by a script before this build. The code declares both groups now, and the role can no longer create one (`docs/design-decisions.md`, decisions 8 and 9). After the destroy of deployment-01 none was left (evidence section 4, block CLEANUP).

```bash
aws logs describe-log-groups --log-group-name-prefix /aws/codebuild/tier2-multi-stage-pipeline --query 'logGroups[].logGroupName' --output json
```

---

### The role of the builds could write to every log group

**Symptom:** the policy allowed three actions of Amazon CloudWatch Logs on `*`, which is every log group of the account.

**Cause:** the code had no log group of its own that the policy could name.

**Fix:** the policy names the two groups of this project and two actions (`docs/design-decisions.md`, decision 8). In deployment-01 it read back so (evidence section 2, block I4).

```bash
aws iam get-role-policy --role-name tier2-multi-stage-pipeline-codebuild-role --policy-name tier2-multi-stage-pipeline-codebuild-policy --query 'PolicyDocument.Statement[0].Resource' --output json
```
