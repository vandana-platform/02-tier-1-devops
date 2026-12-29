# Troubleshooting: CloudWatch Baseline

The numbered sections are known failure scenarios: how AWS and Terraform are documented to fail or to surprise for what this project creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while the project was built.

---

## 1. Terraform Initialization Errors

### `Unsupported Terraform Core version`

**Source:** [Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions)

**Symptom:**
```
Error: Unsupported Terraform Core version
```

**Cause:** The installed Terraform is older than the `required_version` of `versions.tf`, which is `>= 1.5.0`.

**Fix:**
```bash
terraform version
# install a release that meets ">= 1.5.0", then:
terraform init -lockfile=readonly
```

### Provider does not match the lock file

**Source:** [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock), [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)

**Symptom:** The official pages give no fixed message for this case. `terraform init -lockfile=readonly` ends with an error that names the provider and the lock file.

**Cause:** The provider that would be installed differs from the version or the checksums that `.terraform.lock.hcl` records, and the read-only option forbids changing the file.

**Fix:**
```bash
# 1. see whether the lock file was changed
git status --short .terraform.lock.hcl
git diff .terraform.lock.hcl

# 2. restore the committed lock file and initialize again
git checkout -- .terraform.lock.hcl
terraform init -lockfile=readonly
```

---

## 2. Log Group Creation

### `ResourceAlreadyExistsException`

**Source:** [CreateLogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogGroup.html)

**Symptom:**
```
ResourceAlreadyExistsException: The specified resource already exists
```

**Cause:** A log group named `/platform/application` is already in this Region of the account. Log group names must be unique within a Region for an account.

**Fix:**
```bash
# 1. see the log group that holds the name
aws logs describe-log-groups --log-group-name-prefix /platform/application \
  --query 'logGroups[].{name:logGroupName,retention:retentionInDays}' --output table

# 2. deploy under another name
terraform plan -var="log_group_name=/platform/application-2" -out=cloudwatch-baseline-deployment-01.tfplan
```

### A log group name that is not accepted

**Source:** [CreateLogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogGroup.html)

**Symptom:** The official page gives no fixed message. The create call is refused as an invalid parameter.

**Cause:** The name breaks a naming rule: it must be 1 to 512 characters long, may hold only letters, digits, underscore, hyphen, forward slash, period and number sign, and cannot start with `aws/`.

**Fix:**
```bash
terraform plan -var="log_group_name=/platform/my-app" -out=cloudwatch-baseline-deployment-01.tfplan
```

### A retention value that is not accepted

**Source:** [PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html)

**Symptom:** The official page gives no fixed message. The plan or the apply refuses the value of `retention_days`.

**Cause:** The service accepts only the listed numbers of days: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288 and 3653.

**Fix:**
```bash
terraform plan -var="retention_days=14" -out=cloudwatch-baseline-deployment-01.tfplan
```

### A changed name replaces the log group

**Source:** [Working with log groups and log streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)

**Symptom:** The official page gives no message; there is no error. After `log_group_name` is changed, the plan shows the log group to be destroyed and created again.

**Cause:** A log group cannot be renamed. A new name is a new log group, and the events of the old one are not carried over.

**Fix:**
```bash
# read the plan before applying; a replacement deletes the stored events
terraform plan -var="log_group_name=/platform/new-name" -out=cloudwatch-baseline-deployment-01.tfplan
terraform show cloudwatch-baseline-deployment-01.tfplan
```

---

## 3. Alarm Creation and State

### The alarm stays in `INSUFFICIENT_DATA`

**Source:** [Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html), [Configuring how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)

**Symptom:** The official pages give no message; there is no error. The alarm never reads `OK` or `ALARM`, although instances run in the account.

**Cause:** The alarm sets no dimension, so it reads the aggregate of the namespace `AWS/EC2`, which includes only instances with detailed monitoring. Instances with basic monitoring are not included, and metrics of other Regions are never included. With the default missing-data treatment, an evaluation range in which all data points are missing gives `INSUFFICIENT_DATA`.

**Fix:**
```bash
# 1. is there any data for the metric with no dimension? (b3-request.json as in step 9 of the setup guide)
aws cloudwatch get-metric-statistics --cli-input-json file://b3-request.json --query 'length(Datapoints)' --output json

# 2. which instances have detailed monitoring?
aws ec2 describe-instances --query 'Reservations[].Instances[].{id:InstanceId,monitoring:Monitoring.State}' --output table
```

### An alarm of the same name is updated, not refused

**Source:** [PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)

**Symptom:** The official page gives no message; there is no error. After the apply, an alarm that already existed under the name `dev-high-cpu` has the settings of this project.

**Cause:** An alarm name must be unique within the Region. Creating an alarm under an existing name updates that alarm and overwrites its configuration.

**Fix:**
```bash
# before the apply: is the name taken?
aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm \
  --query 'MetricAlarms[].{name:AlarmName,metric:MetricName,namespace:Namespace}' --output table

# if it is, deploy under another prefix
terraform plan -var="environment=lab" -out=cloudwatch-baseline-deployment-01.tfplan
```

### `LimitExceeded`

**Source:** [PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)

**Symptom:** The official page names the error `LimitExceeded` and gives no fixed message.

**Cause:** The account has reached a quota of CloudWatch for alarms in the Region.

**Fix:**
```bash
# 1. count the metric alarms of the Region
aws cloudwatch describe-alarms --alarm-types MetricAlarm --query 'length(MetricAlarms)' --output text

# 2. delete alarms nobody needs, or ask for a higher quota, then apply again
terraform apply cloudwatch-baseline-deployment-01.tfplan
```

### A period or a number of evaluation periods that is not accepted

**Source:** [PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)

**Symptom:** The official page gives no fixed message. The create call is refused after `period` or `evaluation_periods` was changed in `main.tf`.

**Cause:** A period must be 10, 20, 30 or a multiple of 60 seconds. The evaluation periods multiplied by the period cannot be more than 604,800 seconds, and for a period under 3,600 seconds not more than 86,400 seconds.

**Fix:**
```hcl
# main.tf: 2 periods of 120 seconds is 240 seconds, inside both limits
period             = 120
evaluation_periods = 2
```

### The alarm changes state and nobody is told

**Source:** [PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)

**Symptom:** The official page gives no message; there is no error. The alarm reaches `ALARM` and no notification arrives.

**Cause:** An alarm runs the actions of the state it moves to. The alarm of `main.tf` names no action for any state (`docs/design-decisions.md`, decision 5).

**Fix:**
```bash
# confirm that the three action lists are empty
aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm \
  --query 'MetricAlarms[0].{alarm:AlarmActions,ok:OKActions,insufficient:InsufficientDataActions}' --output json
```

---

## 4. Verification

The console view of the same resources is in step 8 of `docs/setup-guide.md`, Via AWS Console.

### The tags of the log group cannot be listed

**Source:** [LogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_LogGroup.html)

**Symptom:** The official page gives no fixed message. `aws logs list-tags-for-resource` is refused for the log group's ARN.

**Cause:** A log group has two forms of ARN. The form with a trailing `:*` is for most actions; listing and changing tags needs the form without it.

**Fix:**
```bash
# the output log_group_arn of this project has no trailing :*
aws logs list-tags-for-resource --resource-arn "$(terraform output -raw log_group_arn)" --query tags --output json
```

### `ResourceAlreadyExistsException` for the test log stream

**Source:** [CreateLogStream](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogStream.html)

**Symptom:**
```
ResourceAlreadyExistsException: The specified resource already exists
```

**Cause:** Step 7 of the setup guide was run twice. Log stream names must be unique within the log group.

**Fix:**
```bash
# the stream is there; go on with the write and the read
aws logs describe-log-streams --log-group-name /platform/application --query 'logStreams[].logStreamName' --output json
```

### `ResourceNotFoundException` for the test log stream

**Source:** [CreateLogStream](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogStream.html)

**Symptom:**
```
ResourceNotFoundException: The specified resource does not exist
```

**Cause:** The log group named in the command does not exist in this Region: the apply has not run, another name was deployed, or the CLI points at another Region.

**Fix:**
```bash
aws configure get region
terraform output log_group_name
```

---

## 5. Terraform State Problems

### `Error acquiring the state lock`

**Source:** [State: Locking](https://developer.hashicorp.com/terraform/language/state/locking)

**Symptom:**
```
Error: Error acquiring the state lock
```

**Cause:** Another Terraform process holds the lock of the local state, or an earlier one ended without releasing it.

**Fix:**
```bash
# 1. make sure no terraform process is still running
pgrep -a terraform

# 2. only then release the lock, with the ID the error printed
terraform force-unlock <LOCK_ID>
```

### Saved plan no longer matches the state

**Source:** [terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)

**Symptom:** The official page gives no fixed message. `terraform apply` refuses the plan file as stale.

**Cause:** The state changed after the plan was saved, so the plan no longer describes the step from the current state.

**Fix:**
```bash
terraform plan -out=cloudwatch-baseline-deployment-01.tfplan
terraform apply cloudwatch-baseline-deployment-01.tfplan
```

---

## Issues Faced During Implementation
*This section documents real issues encountered while building this
module as a personal reference.*

### The resources carried the tags of an older convention

**Symptom:** Before the deployment, each resource in `main.tf` set its own `Environment` and `ManagedBy` tags, and the provider set none. A resource added later would have carried no tag unless its author remembered to copy them.

**Cause:** The code was written before the repository's tag convention, which puts the shared tags in the provider and only `Name` on the resource.

**Fix:** The shared tags moved to `default_tags` in `provider.tf`, with `Project` from the new variable `project_name`, and each resource kept only `Name` (`docs/design-decisions.md`, decision 7). Both resources then read back with exactly the four tags (evidence section 2, blocks I2 and I4).
```hcl
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      Tier      = "tier2"
      ManagedBy = "terraform"
    }
  }
}
```
