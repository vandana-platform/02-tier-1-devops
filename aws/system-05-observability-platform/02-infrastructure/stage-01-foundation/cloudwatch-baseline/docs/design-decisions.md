# Design Decisions: CloudWatch Baseline

This document records the choices made in the code of this project and what each one costs. A statement about this project names the code file, the decision or the evidence section it rests on; statements about how a service or tool behaves link the official documentation they come from.

---

## 1. Single-File Resource Strategy (`main.tf`)

**Decision:** Both resources and the one local value are declared in `main.tf`.

**Rationale:**
- The project has two resources that do not refer to each other; one file shows all of it at once
- Variables, outputs, provider and version constraints keep their own files, which is the split the [Style Guide](https://developer.hashicorp.com/terraform/language/style) recommends
- A reader finds the alarm's settings and the log group's settings side by side

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The whole infrastructure is visible in one short file | The file grows with every alarm or log group that is added |
| No module boundary to learn | Nothing is reusable by another project as it stands |

**When to change:** When a second log group or a set of alarms is added, move logs and alarms into files or modules of their own.

---

## 2. Log Group Name as an Input Variable, with a Generic Default (`variables.tf`)

**Decision:** The log group's name is the variable `log_group_name` in `variables.tf`, with the default `/platform/application`, and `main.tf` uses it for the name and for the `Name` tag.

**Rationale:**
- A log group name must be unique within a Region for an account, so a second deployment in the same Region needs another name ([CreateLogGroup](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_CreateLogGroup.html))
- A log group cannot be renamed; a new name means a new log group ([Working with log groups and log streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)). Making the name an input keeps that choice out of the code
- The default is generic: it does not carry the project's name. It names a path an application team would recognize, which is what the baseline stands for

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same code deploys under any name | The default says nothing about which project made the log group; only the `Project` tag does (decision 7) |
| The `Name` tag always equals the name | Two deployments with the default in one Region collide (`docs/troubleshooting.md`, section 2) |

**When to change:** When more than one team deploys this in one account, give the default a prefix per team or remove the default so that a name must be given.

---

## 3. Seven Days of Retention (`variables.tf`)

**Decision:** The log group keeps its events for the number of days in the variable `retention_days` in `variables.tf`, default `7`, which `main.tf` passes to `retention_in_days`.

**Rationale:**
- By default log events are kept indefinitely and never expire ([What is Amazon CloudWatch Logs?](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/WhatIsCloudWatchLogs.html)). A baseline that sets nothing would store, and bill, everything forever
- Seven days is one of the values the service accepts ([PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html)) and is enough for a lab that is destroyed in the same sitting
- Deployment-01 read the retention back as 7 (evidence section 2, block I1)

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Storage does not grow without bound | Events older than seven days are deleted and cannot be read again |
| The value is an input | Only the values the service lists are accepted ([PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html)) |

Options weighed:

| Option | What it means | Source |
|---|---|---|
| No retention set | Events never expire | [What is Amazon CloudWatch Logs?](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/WhatIsCloudWatchLogs.html) |
| `7`, chosen | Events expire after seven days | `variables.tf`; evidence section 2, block I1 |
| A longer listed value such as `30` or `90` | Events stay for audits and slower investigations, and storage is billed for that long | [PutRetentionPolicy](https://docs.aws.amazon.com/AmazonCloudWatchLogs/latest/APIReference/API_PutRetentionPolicy.html) |

**When to change:** For a workload whose incidents are investigated after more than a week, or whose logs fall under a retention rule, set `retention_days` to the listed value that covers it.

---

## 4. An Alarm with No Dimension: What It Evaluates (`main.tf`)

**Decision:** The alarm in `main.tf` names the metric `CPUUtilization` in the namespace `AWS/EC2` with the statistic `Average` and sets no dimension, a threshold of 80, a period of 120 seconds and 2 evaluation periods.

**Rationale:**
- The project creates no instance, so there is no instance ID the code could name
- With no dimension, CloudWatch returns statistics for all dimensions in the `AWS/EC2` namespace, and only instances with detailed monitoring are included; instances with basic monitoring are not ([Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html))
- Metrics are separate between Regions, so the alarm evaluates one Region only ([Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html))
- A new alarm is set to `INSUFFICIENT_DATA` and then evaluated ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)). The code sets no missing-data treatment, the default is `missing`, and with that setting an evaluation range in which every data point is missing gives `INSUFFICIENT_DATA` ([Configuring how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html))
- So in an account with no instance under detailed monitoring the expected state is `INSUFFICIENT_DATA`. Deployment-01 read that state, with a state reason that says the alarm had not been evaluated yet, and read 0 data points for the metric (evidence section 3, blocks B2 and B3). The state was read, not set by hand
- The alarm goes to `ALARM` when 2 data points in a row, each the average of 120 seconds, are above 80 ([Alarm evaluation](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarm-evaluation.html))

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The code deploys in any account, with no instance to look up | The alarm does not watch a particular instance |
| One alarm covers every instance with detailed monitoring in the Region | An average over all of them can hide one instance at 100 percent |
| The settings are the plain form of a CPU alarm | In an account without such instances the alarm never leaves `INSUFFICIENT_DATA` |

Options weighed:

| Option | What the alarm evaluates | Source |
|---|---|---|
| No dimension, chosen | The aggregate of the namespace in one Region, instances with detailed monitoring only | `main.tf`; [Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html) |
| The dimension `InstanceId` | One instance, which the project would have to create or be given | [Metrics concepts](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/cloudwatch_concepts.html) |
| A missing-data treatment of `notBreaching` | The same metric, with missing points treated as good, so the alarm would read `OK` with no data | [Configuring how CloudWatch alarms treat missing data](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/alarms-and-missing-data.html) |

**When to change:** When this alarm is meant to page someone, give it the dimension of the thing it protects and decide the missing-data treatment on purpose.

---

## 5. No Alarm Action and No Other Consumer (`main.tf`)

**Decision:** The alarm in `main.tf` sets no `alarm_actions`, `ok_actions` or `insufficient_data_actions`, and the code declares no notification topic, no metric filter, no subscription and no encryption key for the log group.

**Rationale:**
- An action needs a target, such as a notification topic, and a target needs someone to receive it; a foundation lab has neither
- Deployment-01 read all three action lists back empty (evidence section 2, block I3)
- The log group is proven by one event written and read back, which needs no consumer (evidence section 3, block B1)
- Leaving these out keeps the project to the two resources that Resources Created in `README.md` lists

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing can notify the wrong person | Nobody is told when the alarm changes state |
| No topic, key or subscription to pay for or clean up | The log group has no encryption key of the account's own: `kms_key_id` is not set in `main.tf` |

**Recommended next step:** Add a notification topic and name it in `alarm_actions`, then prove the path by a state change that is caused on purpose in a test account.

---

## 6. The Alarm's Name Built from `environment` (`main.tf`)

**Decision:** `main.tf` holds the local `alarm_name`, `${var.environment}-high-cpu`, and uses it for the alarm's name and for its `Name` tag.

**Rationale:**
- An alarm name must be unique within the Region of the account, and a call with an existing name updates that alarm instead of failing ([PutMetricAlarm](https://docs.aws.amazon.com/AmazonCloudWatch/latest/APIReference/API_PutMetricAlarm.html)). A prefix per environment keeps two environments in one Region apart
- The name is written once, in the local, so the name and the `Name` tag cannot differ
- The variable `environment` in `variables.tf` builds the alarm's name and is used for nothing else: it sets no tag and changes no other resource

**Trade-offs:**

| Benefit | Cost |
|---|---|
| `dev` and `prod` alarms can live in one Region | A reader may expect `environment` to set a tag or select settings; it does neither |
| One place to change the naming pattern | The log group's name does not follow the same pattern (decision 2) |

**When to change:** When more alarms are added, build every name from one local map so that the pattern stays in one place.

---

## 7. Tags Through the Provider's Default Tags (`provider.tf`)

**Decision:** `provider.tf` sets `Project`, `Tier` and `ManagedBy` in the provider's `default_tags`, and each resource in `main.tf` adds only `Name`.

**Rationale:**
- Default tags are applied by the provider to every resource that supports tags, so a new resource cannot be forgotten ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags))
- `Project` comes from the variable `project_name` in `variables.tf`, default `tier2-cloudwatch-baseline`, so a cleanup can find what this project made
- Both resources read back with exactly the four tags (evidence section 2, blocks I2 and I4)

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One place for the shared tags | A tag on one resource only still has to be written on that resource |
| Every taggable resource is covered | A reader of `main.tf` alone sees one tag, not four |

**When to change:** When an organization requires more tags, such as an owner or a cost center, add them to `default_tags`.

---

## 8. Local State, No Backend (`versions.tf`)

**Decision:** No backend is declared in `versions.tf` or in any other file, so the state is the local file `terraform.tfstate`.

**Rationale:**
- With no backend block Terraform uses the local backend ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local))
- One person deploys and destroys in one sitting, so nothing has to be shared
- A remote backend would be one more resource to create before this one

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | The state exists on one machine only |
| No cost and no access policy for a state bucket | No locking between two people on two machines ([State: Locking](https://developer.hashicorp.com/terraform/language/state/locking)) |

**Production mitigations:**
1. A remote backend with locking and versioning, such as [Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)
2. A state file per environment
3. Access to the state limited to the pipeline that applies

---

## 9. Version Constraints and a Committed Lock File (`versions.tf`)

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the provider `hashicorp/aws` `~> 5.0`, and `.terraform.lock.hcl` is committed with the provider at 5.100.0.

**Rationale:**
- The constraints say which versions are allowed; the lock file records the one that was chosen and its checksums, so every `terraform init` installs the same provider ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock))
- `terraform init -lockfile=readonly` fails instead of changing the lock file ([terraform init](https://developer.hashicorp.com/terraform/cli/commands/init))
- Deployment-01 ran Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS)

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | A provider upgrade is a change of its own, with a new lock file |
| An old Terraform is refused with a clear message ([Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions)) | The lower bound has to be raised by hand when the code starts to need a newer feature |

**When to change:** When a newer provider is needed, run `terraform init -upgrade`, read the plan, and commit the new lock file with the change that needs it.
