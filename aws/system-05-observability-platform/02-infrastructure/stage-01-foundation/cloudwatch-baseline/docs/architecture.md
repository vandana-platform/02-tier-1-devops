# Architecture: CloudWatch Baseline

One CloudWatch Logs log group and one CloudWatch metric alarm in a single Region, declared in one Terraform configuration with local state.

---

## Overview

The project provisions a log group that keeps its log events for 7 days and a metric alarm on the average CPU utilization of the namespace `AWS/EC2`. The two resources do not refer to each other: the alarm watches a metric, not the log group (`main.tf`). The project sits in the Observability Platform, at the foundation stage:

```
aws/
└── system-05-observability-platform/
    └── 02-infrastructure/
        └── stage-01-foundation/
            └── cloudwatch-baseline/
```

---

## Infrastructure Components

The values are those of the code with its defaults (`main.tf`, `variables.tf`):

```
AWS account, Region us-east-1
├── CloudWatch Logs
│   └── Log group: /platform/application
│       ├── retention_in_days = 7
│       └── encryption key: none set in the code
└── CloudWatch alarms
    └── Metric alarm: dev-high-cpu
        ├── metric: CPUUtilization, namespace AWS/EC2, statistic Average
        ├── period = 120 seconds, evaluation_periods = 2
        ├── comparison: GreaterThanThreshold, threshold = 80
        ├── dimensions: none
        └── actions: none
```

---

## Terraform File Responsibilities

| File | Purpose |
|---|---|
| `versions.tf` | Requires Terraform `>= 1.5.0` and the provider `hashicorp/aws` `~> 5.0` |
| `provider.tf` | Configures the AWS provider with `var.aws_region` and the three default tags |
| `variables.tf` | Declares the five input variables and their defaults |
| `main.tf` | Declares the local `alarm_name`, the log group and the metric alarm |
| `outputs.tf` | Declares the three outputs: the log group's name and ARN, the alarm's name |
| `.terraform.lock.hcl` | Records the provider version, 5.100.0, and its checksums |

---

## Resource Architecture

Neither resource depends on the other, so Terraform may create them in any order (`main.tf`):

```
var.log_group_name ──► aws_cloudwatch_log_group.platform
var.retention_days ──►        │
                              └──► outputs: log_group_name, log_group_arn

var.environment ──► local.alarm_name ──► aws_cloudwatch_metric_alarm.high_cpu
                                                │
                                                └──► output: alarm_name
```

### `aws_cloudwatch_log_group`

One log group, `aws_cloudwatch_log_group.platform` in `main.tf`. A log group is a group of log streams that share the same retention, monitoring and access control settings ([Working with log groups and log streams](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/Working-with-log-groups-and-streams.html)).

| Attribute | Value | Source |
|---|---|---|
| `name` | `var.log_group_name`, default `/platform/application` | `main.tf`, `variables.tf` |
| `retention_in_days` | `var.retention_days`, default `7` | `main.tf`, `variables.tf` |
| `tags` | `Name` = the log group's name | `main.tf` |
| `kms_key_id` | not set | `main.tf` |
| `log_group_class` | not set | `main.tf` |

Deployment-01 read the log group back with a retention of 7 days (evidence section 2, block I1).

### `aws_cloudwatch_metric_alarm`

One alarm, `aws_cloudwatch_metric_alarm.high_cpu` in `main.tf`. With no dimension it reads the aggregate of the namespace, which holds only instances with detailed monitoring ([Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html); `docs/design-decisions.md`, decision 4).

| Attribute | Value | Source |
|---|---|---|
| `alarm_name` | `local.alarm_name`, which is `${var.environment}-high-cpu`: `dev-high-cpu` | `main.tf` |
| `metric_name` | `CPUUtilization` | `main.tf` |
| `namespace` | `AWS/EC2` | `main.tf` |
| `statistic` | `Average` | `main.tf` |
| `period` | `120` | `main.tf` |
| `evaluation_periods` | `2` | `main.tf` |
| `comparison_operator` | `GreaterThanThreshold` | `main.tf` |
| `threshold` | `80` | `main.tf` |
| `alarm_description` | `CPU utilization exceeded 80%` | `main.tf` |
| `dimensions` | not set | `main.tf` |
| `alarm_actions`, `ok_actions`, `insufficient_data_actions` | not set | `main.tf` |
| `treat_missing_data` | not set; read back as `missing` | `main.tf`; evidence section 2, block I3 |
| `tags` | `Name` = the alarm's name | `main.tf` |

### Test fixture

The code declares no test fixture. To prove that the log group takes and returns events, deployment-01 wrote one log stream, `plat-test-fixture`, and one log event into it with the AWS CLI, and the destroy removed both with the log group (evidence section 1, block FIXTURE; section 4, block DESTROY).

| Attribute | Value | Source |
|---|---|---|
| Log stream | `plat-test-fixture` | Evidence section 1, block FIXTURE |
| Log events | 1 | Evidence section 3, block B1 |
| Declared in Terraform | no | `main.tf` |

---

## Data Flow

```
terraform plan -out / terraform apply <saved plan>
        │
        ▼
AWS provider (hashicorp/aws 5.100.0, Region from var.aws_region)
        │
        ├──► CloudWatch Logs API ──► log group /platform/application
        │
        └──► CloudWatch API ──────► metric alarm dev-high-cpu
        │
        ▼
terraform.tfstate (local) ──► outputs: log_group_name, log_group_arn, alarm_name
```

After the apply, log events reach the log group only when something writes them; nothing in the code does. The alarm reads the metric by itself and needs no write.

---

## Tagging Strategy

Three tags come from the provider's `default_tags` in `provider.tf`, and each resource adds `Name` in `main.tf` (`docs/design-decisions.md`, decision 7). Both resources read back with exactly these four (evidence section 2, blocks I2 and I4).

| Tag | Value | Set in |
|---|---|---|
| `Project` | `var.project_name`, default `tier2-cloudwatch-baseline` | `provider.tf` |
| `Tier` | `tier2` | `provider.tf` |
| `ManagedBy` | `terraform` | `provider.tf` |
| `Name` | the resource's own name | `main.tf` |

---

## State Management

The code declares no backend, so Terraform uses the local backend and keeps the state in `terraform.tfstate` in the project folder ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local); `docs/design-decisions.md`, decision 8). That is enough for one person and one deployment that is destroyed in the same sitting. It gives no shared access and no locking between machines. A team needs a remote backend with locking, such as the one in [Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3). The state file is not committed.

---

## Region

The Region is `var.aws_region`, default `us-east-1` (`variables.tf`, `provider.tf`). Metrics are separate between Regions, so the alarm reads only the Region it is created in ([Aggregate statistics across resources](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/GetSingleMetricAllDimensions.html)). To deploy elsewhere:

```bash
terraform plan -var="aws_region=us-west-2" -out=cloudwatch-baseline-deployment-01.tfplan
```
