# Setup Guide: CloudWatch Baseline

This guide deploys a CloudWatch Logs log group and a CloudWatch metric alarm with Terraform, proves both, and destroys them.

It demonstrates a saved plan, a log group proven by one event written and read back, and an alarm whose state is read and explained instead of assumed.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/cloudwatch-baseline-deployment-01.txt`. The account ID is masked as `<AWS_ACCOUNT_ID>`, also inside the two ARNs. In your account the ARNs carry your own account ID; the two names are the same unless you override them. The deployment's scripts added `-input=false` and `-no-color` to `terraform apply` and `terraform destroy`, and `-auto-approve` to `terraform destroy` after one typed confirmation; the commands in the steps are the plain forms. Two commands read a small file that holds a time; the steps show how to make each file, and the evidence names the file without printing its time.

---

## Prerequisites

| Requirement | Version or Notes |
|---|---|
| Terraform | `>= 1.5.0` (`versions.tf`); deployment-01 ran 1.14.6 |
| AWS provider | `~> 5.0`, locked at 5.100.0 (`.terraform.lock.hcl`) |
| AWS CLI | Version 2, with a configured profile |
| Permissions | CloudWatch Logs: create, describe, tag and delete a log group, set its retention, create a log stream, write and read log events. CloudWatch: create, describe, tag and delete a metric alarm, read metric statistics |
| Region | `us-east-1` by default (`variables.tf`) |

---

## 1. Navigate to the Project

Move into the project folder; every command below runs from there.

```bash
cd aws/system-05-observability-platform/02-infrastructure/stage-01-foundation/cloudwatch-baseline
```

---

## 2. Configure AWS Credentials

Point the AWS CLI and Terraform at the account and Region to deploy into.

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
```

> Use a named profile. Do not put access keys in the shell history, in a file of the project or in a variable file.

---

## 3. Initialize Terraform

Download the provider the lock file names, without changing the lock file ([terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)).

```bash
terraform init -lockfile=readonly
terraform version
```

Output of `terraform version` in deployment-01:

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 1, block VERSIONS.*
<!-- /evidence -->

---

## 4. Validate the Configuration

Check the formatting and the internal consistency of the code. Neither command reaches AWS.

```bash
terraform fmt -check
terraform validate
```

---

## 5. Review the Execution Plan

Save the plan to a file, so that the apply creates exactly what was reviewed ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)).

```bash
terraform plan -out=cloudwatch-baseline-deployment-01.tfplan
```

The plan must show two resources to add, nothing to change and nothing to destroy: `aws_cloudwatch_log_group.platform` and `aws_cloudwatch_metric_alarm.high_cpu`.

> A saved plan file can hold sensitive values. It is ignored by git in this repository; do not commit it.

---

## 6. Apply the Infrastructure

Apply the saved plan, so that exactly the reviewed changes are made ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)).

```bash
terraform apply cloudwatch-baseline-deployment-01.tfplan
```

Output of deployment-01, with the resource addresses the state listed directly after the apply:

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color cloudwatch-baseline-deployment-01.tfplan
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 2, from terraform state list:
  aws_cloudwatch_log_group.platform
  aws_cloudwatch_metric_alarm.high_cpu
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> From this moment the alarm is billed until it is destroyed (step 11).

---

## 7. Write the Test Event

Create one log stream in the log group and write one log event into it. The code declares neither; they are the test fixture that step 9 reads back, and the destroy removes them with the log group (`docs/architecture.md`, Test fixture).

```bash
printf '[{"timestamp": %s, "message": "PLAT T2-AWS-06 cloudwatch-baseline: the test event of the test fixture."}]' "$(date +%s%3N)" > event.json

aws logs create-log-stream --log-group-name /platform/application --log-stream-name plat-test-fixture

aws logs put-log-events --log-group-name /platform/application --log-stream-name plat-test-fixture \
  --log-events file://event.json --query rejectedLogEventsInfo --output json
```

Output of deployment-01. An answer of `null` means that no event was rejected:

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 1 block FIXTURE -->
```text
one log stream and one log event, made after the apply and removed with the log group by the destroy
the script ran the write of the event inside the folder that holds the file event.json
event.json holds one event: the message of block B1 and, as its time, the moment the script ran
$ aws logs create-log-stream --log-group-name /platform/application --log-stream-name plat-test-fixture
(the command prints nothing when it succeeds)
$ aws logs put-log-events --log-group-name /platform/application --log-stream-name plat-test-fixture --log-events file://event.json --query rejectedLogEventsInfo --output json
null
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 1, block FIXTURE.*
<!-- /evidence -->

> `event.json` holds the time of the event in milliseconds. Remove the file when you are done; it is not part of the project.

---

## 8. Verify the Log Group and the Alarm in AWS

### Via AWS CLI

I1. The log group exists and keeps its events for 7 days:

```bash
aws logs describe-log-groups --log-group-name-prefix /platform/application \
  --query 'logGroups[?logGroupName==`"/platform/application"`].{name:logGroupName,retentionInDays:retentionInDays}' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 2 block I1 -->
```text
$ aws logs describe-log-groups --log-group-name-prefix /platform/application --query 'logGroups[?logGroupName==`"/platform/application"`].{name:logGroupName,retentionInDays:retentionInDays}' --output json
[
    {
        "name": "/platform/application",
        "retentionInDays": 7
    }
]
result: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

I2. The log group carries exactly the four tags. The command needs the log group's ARN without a trailing `:*` ([LogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_LogGroup.html)); take it from the output `log_group_arn`:

```bash
aws logs list-tags-for-resource --resource-arn "$(terraform output -raw log_group_arn)" --query tags --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 2 block I2 -->
```text
$ aws logs list-tags-for-resource --resource-arn arn:aws:logs:us-east-1:<AWS_ACCOUNT_ID>:log-group:/platform/application --query tags --output json
{
    "Project": "tier2-cloudwatch-baseline",
    "ManagedBy": "terraform",
    "Tier": "tier2",
    "Name": "/platform/application"
}
result: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

I3. The alarm has the settings of the code, no dimension and no action:

```bash
aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm \
  --query 'MetricAlarms[0].{AlarmName:AlarmName,MetricName:MetricName,Namespace:Namespace,Statistic:Statistic,Period:Period,EvaluationPeriods:EvaluationPeriods,ComparisonOperator:ComparisonOperator,Threshold:Threshold,Dimensions:Dimensions,AlarmActions:AlarmActions,OKActions:OKActions,InsufficientDataActions:InsufficientDataActions,TreatMissingData:TreatMissingData}' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 2 block I3 -->
```text
$ aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm --query 'MetricAlarms[0].{AlarmName:AlarmName,MetricName:MetricName,Namespace:Namespace,Statistic:Statistic,Period:Period,EvaluationPeriods:EvaluationPeriods,ComparisonOperator:ComparisonOperator,Threshold:Threshold,Dimensions:Dimensions,AlarmActions:AlarmActions,OKActions:OKActions,InsufficientDataActions:InsufficientDataActions,TreatMissingData:TreatMissingData}' --output json
{
    "AlarmName": "dev-high-cpu",
    "MetricName": "CPUUtilization",
    "Namespace": "AWS/EC2",
    "Statistic": "Average",
    "Period": 120,
    "EvaluationPeriods": 2,
    "ComparisonOperator": "GreaterThanThreshold",
    "Threshold": 80.0,
    "Dimensions": [],
    "AlarmActions": [],
    "OKActions": [],
    "InsufficientDataActions": [],
    "TreatMissingData": "missing"
}
count of dimensions: 0
count of actions, all three kinds together: 0
missing-data setting: missing
result: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

I4. The alarm carries exactly the four tags. The command needs the alarm's ARN, which `describe-alarms` returns:

```bash
ALARM_ARN="$(aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm --query 'MetricAlarms[0].AlarmArn' --output text)"
aws cloudwatch list-tags-for-resource --resource-arn "$ALARM_ARN" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 2 block I4 -->
```text
$ aws cloudwatch list-tags-for-resource --resource-arn arn:aws:cloudwatch:us-east-1:<AWS_ACCOUNT_ID>:alarm:dev-high-cpu --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "dev-high-cpu"
    ],
    [
        "Project",
        "tier2-cloudwatch-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
result: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

### Via AWS Console

A reader's guide to the same resources. The labels are those the repository owner read on screen during deployment-01; the evidence stays the CLI checks above, and no screenshot is needed.

The log group:

1. Open the CloudWatch console in the Region of the deployment. In the left menu, under **Logs**, choose **Log Management**.
2. In the box **Filter log groups or try pattern search**, enter `/platform/application`.
3. In the row of `/platform/application`, the column **Retention** shows **1 week**, and the column **Log class** shows **Standard**.
4. Choose the log group's name. The tab **Log streams** lists `plat-test-fixture` once step 7 has run.
5. The tab **Tags** shows **Tags (4)**: `Project` = `tier2-cloudwatch-baseline`, `ManagedBy` = `terraform`, `Tier` = `tier2`, `Name` = `/platform/application`.

The alarm:

1. Open the list of alarms of the CloudWatch console; its heading reads **Alarms (1)** when this is the only alarm in the Region.
2. In the box **Filter alarms**, enter `dev-high-cpu`.
3. In the row of `dev-high-cpu`, the column **State** shows **Insufficient data**, the column **Actions** shows **No actions**, and the column **Conditions** shows **CPUUtilization > 80 for 2 datapoints within 4 minutes**.
4. Choose the alarm's name. The tab **Tags** shows **Tags (4)**: `ManagedBy` = `terraform`, `Name` = `dev-high-cpu`, `Project` = `tier2-cloudwatch-baseline`, `Tier` = `tier2`.

The menu entry that leads to the list of alarms and the labels of the alarm's tab **Details** were not read during deployment-01 and are not described here.

### Via Terraform Output

```bash
terraform output
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
alarm_name = "dev-high-cpu"
log_group_arn = "arn:aws:logs:us-east-1:<AWS_ACCOUNT_ID>:log-group:/platform/application"
log_group_name = "/platform/application"
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## 9. Prove the Behavior

B1. The log group takes an event and returns it. Read the stream of step 7 from its start; the message read must equal the message written:

```bash
aws logs get-log-events --log-group-name /platform/application --log-stream-name plat-test-fixture \
  --start-from-head --query 'events[].message' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 3 block B1 -->
```text
$ aws logs get-log-events --log-group-name /platform/application --log-stream-name plat-test-fixture --start-from-head --query 'events[].message' --output json
[
    "PLAT T2-AWS-06 cloudwatch-baseline: the test event of the test fixture."
]
log stream: plat-test-fixture
message written: PLAT T2-AWS-06 cloudwatch-baseline: the test event of the test fixture.
message read: PLAT T2-AWS-06 cloudwatch-baseline: the test event of the test fixture.
the message read equals the message written: yes
events in the stream: 1; write attempts of this script in all its runs: 1
reads made until this answer: 1
result of B1: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

B2. The alarm's state, read and not set. With no dimension and no instance under detailed monitoring in the account, the expected state is `INSUFFICIENT_DATA` (`docs/design-decisions.md`, decision 4):

```bash
aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm \
  --query 'MetricAlarms[0].{StateValue:StateValue,StateReason:StateReason}' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 3 block B2 -->
```text
$ aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm --query 'MetricAlarms[0].{StateValue:StateValue,StateReason:StateReason}' --output json
{
    "StateValue": "INSUFFICIENT_DATA",
    "StateReason": "Unchecked: Initial alarm creation"
}
the state was read; it was not set by hand
expected for this alarm in this account: INSUFFICIENT_DATA (no dimension, no instance with detailed monitoring)
result of B2: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

In deployment-01 the state reason shows that the alarm had not been evaluated yet when it was read. B3 shows what an evaluation would find.

B3. The metric the alarm watches has no data points with no dimension, which is why the state does not change. The request names the last hour:

```bash
printf '{"Namespace": "AWS/EC2", "MetricName": "CPUUtilization", "StartTime": "%s", "EndTime": "%s", "Period": 120, "Statistics": ["Average"]}' \
  "$(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > b3-request.json

aws cloudwatch get-metric-statistics --cli-input-json file://b3-request.json --query 'length(Datapoints)' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 3 block B3 -->
```text
$ aws cloudwatch get-metric-statistics --cli-input-json file://b3-request.json --query 'length(Datapoints)' --output json
0
the request file names: namespace AWS/EC2, metric CPUUtilization, statistic Average, period 120 seconds, no dimension,
and as its time range the hour that ended when the script ran
count of data points: 0
result of B3: PASS
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

> In an account that has instances with detailed monitoring, B3 returns data points and B2 reads `OK` or `ALARM`. That is the alarm working, not a failed check; see section 3 of `docs/troubleshooting.md`.

---

## 10. Review Terraform State

List what Terraform manages. It must be the two addresses of the plan.

```bash
terraform state list
```

> The state file holds the log group's ARN with the account ID. Do not commit it and do not paste it anywhere.

---

## 11. Destroy the Infrastructure

Remove everything the state lists. The log stream and the event of step 7 go with the log group.

```bash
terraform destroy
```

Output of deployment-01, with the log streams read before the destroy and the read-back after it:

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the commands of this block after one typed yes given to the script
the log streams of the log group, read before the destroy; the test stream and its event are removed with the log group:
$ aws logs describe-log-streams --log-group-name /platform/application --query 'logStreams[].logStreamName' --output json
[
    "plat-test-fixture"
]
then the destroy:
$ terraform destroy -input=false -no-color -auto-approve
Destroy complete! Resources: 2 destroyed.
resource addresses in the state directly before the destroy, 2, from terraform state list:
  aws_cloudwatch_log_group.platform
  aws_cloudwatch_metric_alarm.high_cpu
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and the log group and the alarm were both read as absent
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. A name that is not in the answer is absent:

```bash
aws logs describe-log-groups --log-group-name-prefix /platform/application --query 'logGroups[].logGroupName' --output json
aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm CompositeAlarm \
  --query '[MetricAlarms[].AlarmName, CompositeAlarms[].AlarmName][]' --output json
```

<!-- evidence: cloudwatch-baseline-deployment-01.txt section 4 block CLEANUP -->
```text
each check is one read-only call to the account after the destroy; a name that is not in the answer is absent
$ aws logs describe-log-groups --log-group-name-prefix /platform/application --query 'logGroups[].logGroupName' --output json
$ aws cloudwatch describe-alarms --alarm-names dev-high-cpu --alarm-types MetricAlarm CompositeAlarm --query '[MetricAlarms[].AlarmName, CompositeAlarms[].AlarmName][]' --output json
the log group /platform/application: absent
the alarm dev-high-cpu: absent
the local state lists no resource: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent at the first read and were repeated until they were: none
result of the cleanup: PASS, nothing of this deployment is left
```
*Source: `docs/evidence/cloudwatch-baseline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> Cost. The rates deployment-01 read from the AWS Price List service for `us-east-1`, by `aws pricing get-products --service-code AmazonCloudWatch`: USD 0.10 per alarm metric per month, USD 0.50 per GB of log data ingested, USD 0.03 per GB of log storage per month. No free allowance was read. At those rates one alarm that exists for an hour and one event of under a kilobyte cost well under one cent. Read the rates again before you rely on them; they change.

---

## Optional: Other Names, Retention or Region

Override a default on the command line ([Use input variables to add module arguments](https://developer.hashicorp.com/terraform/language/values/variables)):

```bash
terraform plan -var="log_group_name=/platform/payments" -var="environment=test" -var="retention_days=30" \
  -out=cloudwatch-baseline-deployment-01.tfplan
```

Or keep the values in a variable file, which is not committed:

```bash
cat > terraform.tfvars <<'TFVARS'
log_group_name = "/platform/payments"
environment    = "test"
retention_days = 30
aws_region     = "us-west-2"
TFVARS
terraform plan -out=cloudwatch-baseline-deployment-01.tfplan
```

> With another `environment` the alarm is named `<environment>-high-cpu`; with another `log_group_name` the commands of steps 7 to 11 take that name. `retention_days` accepts only the values the service lists ([PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html)).
