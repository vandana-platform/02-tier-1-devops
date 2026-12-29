# Interview Questions: CloudWatch Baseline

Questions and answers on CloudWatch Logs, CloudWatch alarms and the Terraform that declares them in this project.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/cloudwatch-baseline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational CloudWatch Concepts

**Q1. What does this project build, in one sentence?**

One CloudWatch Logs log group that keeps its events for 7 days and one CloudWatch metric alarm on the average CPU utilization of the namespace `AWS/EC2`, both declared in `main.tf`. The two do not refer to each other: the alarm watches a metric, not the log group.

**Q2. What is the difference between a log event, a log stream and a log group?**

A log stream is a sequence of log events that share the same source, and a log group is a group of log streams that share the same retention, monitoring and access control settings ([Amazon CloudWatch Logs concepts](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatchLogsConcepts.html), [Working with log groups and log streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)). In this project the log group is `aws_cloudwatch_log_group.platform` in `main.tf`; the one stream and the one event of deployment-01 were written by the AWS CLI as a test fixture (evidence section 1, block FIXTURE).

```mermaid
flowchart TD
    G["Log group: /platform/application<br/>retention 7 days"] --> S["Log stream: plat-test-fixture"]
    S --> E["Log event: one message and its time"]
```

**Q3. What is a metric, a namespace and a dimension?**

A namespace is a container for metrics, and metrics in different namespaces are isolated from each other; AWS services use names of the form `AWS/service`, such as `AWS/EC2` ([Metrics concepts](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch_concepts.html)). A dimension narrows a metric to one thing, such as one instance. The alarm in `main.tf` names the metric `CPUUtilization` and the namespace `AWS/EC2` and sets no dimension, which is decision 4 of `docs/design-decisions.md`.

**Q4. What are the states of a CloudWatch alarm?**

`OK`, `ALARM` and `INSUFFICIENT_DATA`. A new metric alarm is set to `INSUFFICIENT_DATA` at once, is then evaluated, and moves to the state the data gives ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)). Deployment-01 read `INSUFFICIENT_DATA` for this project's alarm (evidence section 3, block B2).

**Q5. Do logs and metrics have anything to do with each other in this project?**

No. The log group stores events; the alarm reads a metric that Amazon EC2 publishes. Nothing in `main.tf` turns log events into a metric, and the project declares no metric filter (`docs/design-decisions.md`, decision 5). A reader should not expect the alarm to react to what is written to the log group.

---

## CloudWatch Logs: Log Groups and Retention

**Q6. What happens to log events if no retention is set?**

They are kept indefinitely and never expire, which is the default ([What is Amazon CloudWatch Logs?](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/WhatIsCloudWatchLogs.html)). This project sets `retention_in_days` from the variable `retention_days`, default 7 (`variables.tf`, `main.tf`), so storage does not grow without bound (`docs/design-decisions.md`, decision 3).

**Q7. Can any number of days be used for retention?**

No. The service accepts a fixed list of values, from 1 day up to 3653 days ([PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html)). A value outside the list is refused; section 2 of `docs/troubleshooting.md` gives the list.

**Q8. How was the retention of this log group proven?**

By reading it back from the account, not from the Terraform state: `aws logs describe-log-groups` returned the name with `retentionInDays` 7 (evidence section 2, block I1). The console showed the same as one week (`docs/setup-guide.md`, step 8).

**Q9. What rules does a log group name follow, and can a log group be renamed?**

The name must be unique within a Region for an account, 1 to 512 characters long, made of letters, digits and a few punctuation characters, and it cannot start with `aws/` ([CreateLogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogGroup.html)). A log group cannot be renamed; another name means another log group ([Working with log groups and log streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)). That is why the name is an input variable here (`docs/design-decisions.md`, decision 2).

**Q10. How do you prove that a log group works, and not only that it exists?**

Write an event and read it back. Deployment-01 created the stream `plat-test-fixture`, wrote one event with `put-log-events`, read the stream from its start with `get-log-events`, and compared the message read with the message written (evidence section 1, block FIXTURE; section 3, block B1). Existence alone was the inspection check I1.

```mermaid
flowchart LR
    W["put-log-events<br/>one event"] --> G["Log group<br/>/platform/application"]
    G --> R["get-log-events<br/>from the head"]
    R --> C{"message read<br/>equals message written?"}
    C -->|yes| P["B1: PASS"]
```

**Q11. Why did listing the log group's tags need a particular form of its ARN?**

A log group has an ARN with a trailing `:*` and one without, and the tag actions need the one without ([LogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_LogGroup.html)). The output `log_group_arn` of `outputs.tf` has no trailing `:*`, as the placed output shows (evidence section 1, block OUTPUTS), so the tag check used it as it is (evidence section 2, block I2).

---

## CloudWatch Alarms: Evaluation and State

**Q12. What do period, evaluation periods and threshold mean for this alarm?**

The period is the length of time that makes one data point; the evaluation periods are how many of the most recent data points are looked at ([Alarm evaluation](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarm-evaluation.html)). `main.tf` sets a period of 120 seconds, 2 evaluation periods, the statistic `Average` and a threshold of 80 with `GreaterThanThreshold`. So the alarm goes to `ALARM` when two data points in a row, each an average over 120 seconds, are above 80. The console words it as more than 80 for 2 data points within 4 minutes (`docs/setup-guide.md`, step 8).

**Q13. The alarm names no instance. What does it evaluate?**

With no dimension, CloudWatch returns statistics for all dimensions in the `AWS/EC2` namespace, and that aggregate includes only instances with detailed monitoring; instances with basic monitoring are not included ([Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html)). Metrics are separate between Regions, so it is one Region only. `docs/design-decisions.md`, decision 4, records this as the design decision of the project.

```mermaid
flowchart TD
    A["Alarm dev-high-cpu<br/>no dimension"] --> N["Namespace AWS/EC2, one Region"]
    N --> D["Instances with detailed monitoring: included"]
    N --> B["Instances with basic monitoring: not included"]
    D --> V{"Any data points?"}
    V -->|no| I["INSUFFICIENT_DATA"]
    V -->|yes| O["OK or ALARM"]
```

**Q14. Why was the alarm in `INSUFFICIENT_DATA`, and is that a failure?**

It is the expected state, not a failure. The account had no instance with detailed monitoring, so the metric had no data points with no dimension: deployment-01 read 0 (evidence section 3, block B3). The code sets no missing-data treatment, the default is `missing`, and with it an evaluation range in which all data points are missing gives `INSUFFICIENT_DATA` ([Configuring how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)). The state was read from the account and not set by hand (evidence section 3, block B2).

**Q15. Did deployment-01 show the alarm being evaluated?**

No, and the documents do not claim it. The state reason read with the state says the alarm had not been checked since it was created (evidence section 3, block B2). What the evidence proves is the state that was read and that the metric had no data; that an evaluation with no data keeps `INSUFFICIENT_DATA` is the documented behavior ([Configuring how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)).

**Q16. What are the ways an alarm can treat missing data?**

Four: `notBreaching` treats missing points as good, `breaching` as bad, `ignore` keeps the current state, and `missing`, the default, lets the alarm go to `INSUFFICIENT_DATA` when all points of the evaluation range are missing ([Configuring how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html)). This project leaves the setting out of `main.tf`, and it read back as `missing` (evidence section 2, block I3).

| Treatment | A window with no data | Fits |
|---|---|---|
| `missing` | `INSUFFICIENT_DATA` | A metric that should always report |
| `notBreaching` | Counted as within the threshold | A metric that reports only when something happens |
| `breaching` | Counted as over the threshold | A heartbeat, where silence is the failure |
| `ignore` | The state stays as it was | A metric with known gaps |

**Q17. What happens when this alarm reaches `ALARM`?**

Nothing beyond the state change. An alarm runs the actions of the state it moves to ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)), and `main.tf` names none; deployment-01 read all three action lists back empty (evidence section 2, block I3). `docs/design-decisions.md`, decision 5, names a notification topic as the next step.

**Q18. What would you change to make this a real CPU alarm for one service?**

Give it the dimension of what it protects, decide the missing-data treatment on purpose, and add an action. A per-instance alarm also works with basic monitoring, which the aggregate does not ([Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html)). In the code that is a `dimensions` argument and an `alarm_actions` argument in `main.tf`; `docs/design-decisions.md`, decisions 4 and 5, say when.

**Q19. What happens if an alarm of the same name already exists when Terraform applies?**

The create call updates the existing alarm and overwrites its configuration; it does not fail ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)). That is why the alarm's name carries a prefix from the variable `environment` (`docs/design-decisions.md`, decision 6), and why section 3 of `docs/troubleshooting.md` checks the name before an apply in a shared account.

---

## Terraform Patterns

**Q20. Why is the alarm's name a local value and not written twice?**

`main.tf` uses the name for `alarm_name` and for the `Name` tag. Writing `${var.environment}-high-cpu` once, in the local `alarm_name`, means the two cannot differ (`docs/design-decisions.md`, decision 6).

**Q21. What does the variable `environment` do in this project?**

Only one thing: it is the first part of the alarm's name (`variables.tf`, `main.tf`). It sets no tag and selects no settings. The tags come from `default_tags` in `provider.tf` and hold no environment (`docs/design-decisions.md`, decisions 6 and 7).

**Q22. How are the tags applied, and how was that proven?**

`provider.tf` sets `Project`, `Tier` and `ManagedBy` as default tags, which the provider applies to every resource that supports tags ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)); each resource adds `Name` in `main.tf`. Both resources read back with exactly those four (evidence section 2, blocks I2 and I4).

**Q23. Why was the plan saved to a file before the apply?**

So that the apply makes exactly the changes that were reviewed, and nothing that changed in between ([terraform plan command](https://developer.hashicorp.com/terraform/cli/commands/plan)). Deployment-01 applied `cloudwatch-baseline-deployment-01.tfplan`, and the placed output shows 2 added and the two addresses the state listed afterwards (evidence section 1, block APPLY).

```mermaid
flowchart LR
    P["terraform plan -out"] --> F["saved plan file"]
    F --> R["review: 2 to add"]
    R --> A["terraform apply <saved plan>"]
    A --> S["state lists the same 2 addresses"]
```

**Q24. In which order does Terraform create the two resources?**

In no fixed order. Neither resource refers to the other in `main.tf`, so there is no dependency between them, and Terraform may create them in parallel (`docs/architecture.md`, Resource Architecture).

**Q25. What do the version constraint and the lock file each do?**

`versions.tf` says which versions are allowed, `>= 1.5.0` for Terraform and `~> 5.0` for the provider. `.terraform.lock.hcl` records the provider version that was chosen and its checksums, so every initialization installs the same one ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). Deployment-01 ran Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS; `docs/design-decisions.md`, decision 9).

---

## Security

**Q26. Which permissions does a deployment of this project need?**

For CloudWatch Logs: create, describe, tag and delete a log group and set its retention; for the test fixture, create a log stream and write and read log events. For CloudWatch: create, describe, tag and delete a metric alarm and read metric statistics. The Prerequisites table of `docs/setup-guide.md` lists them by kind, not as a policy document.

**Q27. Is the log data encrypted with a key of the account?**

Not by this code: `main.tf` sets no `kms_key_id` on the log group, and `docs/design-decisions.md`, decision 5, lists the key among what the baseline leaves out.

**Q28. What in this project must not be committed or pasted?**

The state file and the saved plan, which hold the log group's ARN with the account ID, and any variable file. In every document and in the evidence file the account ID is masked as `<AWS_ACCOUNT_ID>` (evidence section 1, block OUTPUTS), and `docs/setup-guide.md`, step 10, repeats the warning for the state.

---

## Production Readiness

**Q29. What is missing before this could be used in production?**

A remote state backend with locking (`docs/design-decisions.md`, decision 8), an alarm that watches a named thing and notifies someone (decisions 4 and 5), a retention that matches the workload's rules (decision 3), and an encryption key where the data needs one. The foundation stage leaves these out on purpose and says so.

**Q30. How would you run this for several environments?**

One state per environment, the same code, and different values of `environment`, `log_group_name` and `retention_days` by variable file (`docs/setup-guide.md`, Optional section). The log group's default name does not follow the environment, so it needs an override per environment in one Region (`docs/design-decisions.md`, decision 2).

| Setting | `dev` | Production |
|---|---|---|
| State | Local file | Remote backend with locking ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)) |
| `retention_days` | `7` | A listed value that fits the workload |
| Alarm | No dimension, no action | A dimension and a notification |

**Q31. When would you turn the two resources into modules?**

When a second log group or a set of alarms appears. With two resources that share nothing, one file is the clearer form (`docs/design-decisions.md`, decision 1).

---

## DevOps and Platform Engineering

**Q32. How would a pipeline apply this safely?**

Plan in one job, keep the plan file as an artifact, review it, and apply that file in a later job, without interactive prompts ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)). The scripts of deployment-01 did the same by hand: `terraform apply -input=false -no-color` with the saved plan (evidence section 1, block APPLY).

**Q33. How was the cleanup proven?**

By the account's own answers after the destroy, each name by its own call: the log group absent, the alarm absent, and the local state empty (evidence section 4, block CLEANUP). The destroy removed the same 2 addresses the state listed after the apply (evidence section 4, block DESTROY).

```mermaid
flowchart LR
    D["terraform destroy<br/>2 destroyed"] --> L["describe-log-groups:<br/>name absent"]
    D --> A["describe-alarms:<br/>name absent"]
    L --> P["Cleanup: PASS"]
    A --> P
```

**Q34. How would you keep log cost under control across many teams?**

Set a retention on every log group, as this code does (`docs/design-decisions.md`, decision 3), and consider an account-level retention policy, which sets the retention for the log groups it applies to ([Working with log groups and log streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)). Tag every log group with its project, as `provider.tf` does, so that cost can be traced.
