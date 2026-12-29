# CloudWatch Baseline

Provisions an Amazon CloudWatch Logs log group with a fixed retention and one CloudWatch metric alarm on CPU utilization, using Terraform as part of the **Observability Platform infrastructure foundation**.

The purpose of this project is to demonstrate how a baseline for logs and alarms can be provisioned using **Infrastructure as Code (IaC)**, and proven by inspection, by a test event written to the log group and read back, and by reading the state the alarm takes.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-05: Observability Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level observability capability** for the Observability Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_cloudwatch_log_group` | Log group `/platform/application` that keeps its log events for 7 days |
| `aws_cloudwatch_metric_alarm` | Alarm `dev-high-cpu` on the average of `CPUUtilization` in the namespace `AWS/EC2`, above 80 for 2 periods of 120 seconds, with no dimension and no action |

The alarm names no instance and notifies nobody. What it evaluates, and why its state in an account without monitored instances is `INSUFFICIENT_DATA`, is in `docs/design-decisions.md`, decisions 4 and 5.

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |

---

## Project Structure

```
cloudwatch-baseline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # Log group, metric alarm and the local that names the alarm
├── outputs.tf           # Output values (log group name, log group ARN, alarm name)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region the provider is configured with |
| `project_name` | `string` | `tier2-cloudwatch-baseline` | Value of the `Project` tag on every taggable resource |
| `environment` | `string` | `dev` | First part of the alarm's name, `<environment>-high-cpu`. It is used for nothing else |
| `log_group_name` | `string` | `/platform/application` | Name of the log group, and value of its `Name` tag |
| `retention_days` | `number` | `7` | Days the log group keeps its log events |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -out=cloudwatch-baseline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply cloudwatch-baseline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy
```

> The alarm is billed for as long as it exists, and log data for what is ingested and stored. The rates this deployment read are in step 11 of `docs/setup-guide.md`, with their source. Destroy when you are done, then confirm the cleanup as that step does.

---

## Outputs

After a successful `terraform apply`, the following values are returned:

| Output | Description |
|---|---|
| `log_group_name` | The name of the log group |
| `log_group_arn` | The ARN of the log group |
| `alarm_name` | The name of the alarm |

Output of deployment-01, placed by script from the evidence file. The account ID is masked as `<AWS_ACCOUNT_ID>`:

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

## Verification Results

From deployment-01, recorded in `docs/evidence/cloudwatch-baseline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 2 added | Done | Section 1, block APPLY |
| Test fixture: one log stream and one log event written to the log group | Done | Section 1, block FIXTURE |
| I1: the log group exists with a retention of 7 days | PASS | Section 2, block I1 |
| I2: the log group carries exactly the four tags | PASS | Section 2, block I2 |
| I3: the alarm has the settings of the code, no dimension and no action | PASS | Section 2, block I3 |
| I4: the alarm carries exactly the four tags | PASS | Section 2, block I4 |
| B1: the test event is read back from the log group and equals the message written | PASS | Section 3, block B1 |
| B2: the alarm's state, read and not set by hand, is `INSUFFICIENT_DATA` | PASS | Section 3, block B2 |
| B3: the metric the alarm watches has 0 data points with no dimension | PASS | Section 3, block B3 |
| Destroy: the same 2 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the log group and the alarm are absent | PASS | Section 4, block CLEANUP |

B2 records the state of an alarm that had not been evaluated yet; B3 shows why the state stays: the metric has no data points (`docs/design-decisions.md`, decision 4). The console view of the same resources is in step 8 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**`ResourceAlreadyExistsException` when the log group is created**

A log group of the same name is already in the Region of the account. See section 2 of `docs/troubleshooting.md`.

**The alarm stays in `INSUFFICIENT_DATA`**

With no dimension the alarm reads an aggregate that holds only instances with detailed monitoring. See section 3 of `docs/troubleshooting.md`.

**The resources carried the tags of an older convention**

This happened in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- CloudWatch Logs log groups, log streams and retention
- CloudWatch metric alarms: period, evaluation periods, threshold and the three states
- What an alarm with no dimension evaluates, and why missing data leaves it in `INSUFFICIENT_DATA`
- Proving a log group by writing one event and reading it back
- Applying a saved plan so that what was reviewed is what is created
- Terraform lifecycle management (`init`, `plan`, `apply`, `destroy`)
- Verifying a cleanup resource by resource via the AWS CLI
