# Secrets Manager Integration

Provisions one secret in AWS Secrets Manager, whose password never stands in the Terraform state or in a saved plan, and an IAM role for Amazon EC2 that may read this one secret and nothing else, using Terraform as part of the **Security Platform services**.

The purpose of this project is to demonstrate how a credential and the right to read it can be provisioned using **Infrastructure as Code (IaC)** without the credential passing through the code's own files, and proven by inspection, by a real read on an instance and by a read that is refused.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-06: Security Platform |
| Capability Layer | 03-services |
| Infrastructure Stage | stage-02-production |

This project represents a **production-stage secret storage capability**. What it still leaves out of a production setup is named in `docs/design-decisions.md`, decisions 4, 5 and 10.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_secretsmanager_secret` | The secret `tier2-secrets-manager-integration-db-credentials`, encrypted with the AWS managed key |
| `aws_secretsmanager_secret_version` | Its value: a user name and a generated password as JSON, handed over by a write-only argument |
| `aws_iam_role` | The role that only Amazon EC2 can assume |
| `aws_iam_policy` | One permission, `secretsmanager:GetSecretValue`, on this one secret |
| `aws_iam_role_policy_attachment` | Attaches the policy to the role |
| `aws_iam_instance_profile` | The container that lets an instance use the role |

That is six resources. The password itself is an ephemeral value and no resource in the state. A test fixture in `fixture.tf` adds two more, only when `enable_test_fixture` is true: one small instance and its security group. It proves behavior and is not part of what this project provides (`docs/design-decisions.md`, decision 8).

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.11.0`, the first version with write-only arguments | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| Providers | AWS `~> 5.89`, locked at 5.100.0, and random `~> 3.7`, locked at 3.8.1 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0), [hashicorp/random 3.8.1](https://registry.terraform.io/providers/hashicorp/random/3.8.1) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| A default VPC | Only for the test fixture | [Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html) |

---

## Project Structure

```
secrets-manager-integration/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # The secret and its value, the role, its policy and the instance profile
├── fixture.tf           # Test fixture, off by default
├── outputs.tf           # Output values (names and ARNs, never the password)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region of the secret and of the test fixture |
| `project_name` | `string` | `tier2-secrets-manager-integration` | Value of the `Project` tag and the base of every name |
| `db_username` | `string` | `dbadmin` | User name stored beside the password. It is no secret itself |
| `secret_recovery_window_days` | `number` | `0` | Days AWS keeps a deleted secret: 0, or 7 to 30. 0 is for a lab only |
| `enable_test_fixture` | `bool` | `false` | Creates the test instance that reads the secret. Used only to prove behavior |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -var enable_test_fixture=true -out=secrets-manager-integration-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply secrets-manager-integration-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy -var enable_test_fixture=true
```

> These commands include the test fixture, as deployment-01 did; without the `-var` option only the six resources of the project are created. The secret, the test instance and its public address cost money from the apply until the destroy. The destroy deletes the secret and its password at once and for good, because the recovery window is 0. The rates and the cleanup are in step 10 of `docs/setup-guide.md`.

---

## Outputs

After a successful `terraform apply`, these values are returned. None holds the password:

| Output | Description |
|---|---|
| `secret_arn` | The ARN of the secret. It holds the AWS account number |
| `secret_name` | The name of the secret |
| `consumer_role_arn` | The ARN of the role that can read the secret. It holds the AWS account number |
| `consumer_role_name` | The name of that role |

Output of deployment-01, placed by script from the evidence file. The account number is masked:

<!-- evidence: secrets-manager-integration-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
consumer_role_arn = "arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-secrets-manager-integration-consumer-role"
consumer_role_name = "tier2-secrets-manager-integration-consumer-role"
secret_arn = "arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:tier2-secrets-manager-integration-db-credentials-XEAtpK"
secret_name = "tier2-secrets-manager-integration-db-credentials"
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, made with the test fixture on and recorded in `docs/evidence/secrets-manager-integration-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 8 added, 6 of the project and 2 of the test fixture | Done | Section 1, block APPLY |
| I1: the secret exists with the AWS managed key, no rotation, no replica and no resource policy | PASS | Section 2, block I1 |
| I2: it has exactly one version, labelled `AWSCURRENT` | PASS | Section 2, block I2 |
| I3: the role trusts Amazon EC2 only, has one attached policy and no inline policy, and is in the instance profile | PASS | Section 2, block I3 |
| I4: the policy allows one action on this one secret | PASS | Section 2, block I4 |
| I5: the tags of the secret, role, policy, instance profile, security group, instance and root volume | PASS | Section 2, block I5 |
| I6: neither the plan nor the state, also after a refresh, holds the password | PASS | Section 2, block I6 |
| I7: the fixture has no inbound rule, HTTPS out only, no key pair and an encrypted volume | PASS | Section 2, block I7 |
| B1: the instance reads the secret with the role | PASS | Section 3, block B1 |
| B2: the same instance is refused another secret | PASS | Section 3, block B2 |
| B3: by the policy simulator the role may read this secret, and may not read another one, change this one or delete it | PASS | Section 3, block B3 |
| Destroy: the same 8 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the secret, role, policy, instance profile, security group and volume are absent, the instance is terminated | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**The name of the secret is still taken after a destroy**

A secret deleted with a recovery window keeps its name until the window ends. See section 2 of `docs/troubleshooting.md`.

**A new password does not reach the secret**

Terraform writes the value again only when `secret_string_wo_version` is raised. See section 3 of `docs/troubleshooting.md`.

**The password stood in the state**

Found in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- Generating a credential with Terraform so that neither the state nor a saved plan holds it, and knowing what makes it change
- Giving one role one action on one secret, and handing the role to an instance through an instance profile
- Proving that a secret can be read, and that another one cannot, without ever printing a value
- Naming what is still missing for production: a recovery window, rotation and shared state
