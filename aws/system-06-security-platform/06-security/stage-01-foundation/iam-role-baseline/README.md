# IAM Role Baseline

Provisions an IAM role that only the Amazon EC2 service can assume, a customer managed read-only policy, and the attachment between them, using Terraform as part of the **Security Platform infrastructure foundation**.

The purpose of this project is to demonstrate how a baseline identity can be provisioned using **Infrastructure as Code (IaC)**, and proven by inspection and by policy simulation that the role grants what its policy says and nothing more.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-06: Security Platform |
| Capability Layer | 06-security |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level identity capability** for the Security Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_iam_role` | Role `ec2-baseline-role` with a trust policy that lets the service principal `ec2.amazonaws.com` call `sts:AssumeRole` |
| `aws_iam_policy` | Customer managed policy `ec2-read-only-policy` that allows `ec2:Describe*` on all resources |
| `aws_iam_role_policy_attachment` | Attaches the policy to the role |

The code creates no instance profile, so no instance can use the role as it stands (`docs/design-decisions.md`, decision 10).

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
iam-role-baseline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # IAM role, IAM policy and the attachment
├── outputs.tf           # Output values (role name, role ARN, policy ARN)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region the provider is configured with |
| `role_name` | `string` | `ec2-baseline-role` | Name of the IAM role, and value of its `Name` tag |
| `policy_name` | `string` | `ec2-read-only-policy` | Name of the IAM policy, and value of its `Name` tag |
| `project_name` | `string` | `tier2-iam-role-baseline` | Value of the `Project` tag on every taggable resource |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -out=iam-role-baseline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply iam-role-baseline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy
```

> IAM is offered at no additional charge ([AWS IAM FAQs](https://aws.amazon.com/iam/faqs/)), so nothing here is billed while it exists. Destroy all the same: a role nobody maintains is an identity nobody watches. Then confirm the cleanup as step 10 of `docs/setup-guide.md` does.

---

## Outputs

After a successful `terraform apply`, the following values are returned:

| Output | Description |
|---|---|
| `iam_role_name` | The name of the IAM role |
| `iam_role_arn` | The ARN of the IAM role |
| `policy_arn` | The ARN of the IAM policy |

Output of deployment-01, placed by script from the evidence file. The account ID is masked as `<AWS_ACCOUNT_ID>`:

<!-- evidence: iam-role-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
iam_role_arn = "arn:aws:iam::<AWS_ACCOUNT_ID>:role/ec2-baseline-role"
iam_role_name = "ec2-baseline-role"
policy_arn = "arn:aws:iam::<AWS_ACCOUNT_ID>:policy/ec2-read-only-policy"
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, recorded in `docs/evidence/iam-role-baseline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 3 added | Done | Section 1, block APPLY |
| I1: the trust policy has one statement, for the service principal `ec2.amazonaws.com` only | PASS | Section 2, block I1 |
| I2: the policy's default version allows `ec2:Describe*` on `*`, and the policy is attached once | PASS | Section 2, block I2 |
| I3: the role has one attached policy, the project's, and no inline policy | PASS | Section 2, block I3 |
| I4: the role and the policy each carry exactly the four tags | PASS | Section 2, block I4 |
| I5: the role is in no instance profile | PASS | Section 2, block I5 |
| B1: the role's policies allow two EC2 describe actions (policy simulation) | PASS | Section 3, block B1 |
| B2: four other actions are denied, each by implicit deny (policy simulation) | PASS | Section 3, block B2 |
| Destroy: the same 3 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the role, the policy, its versions and an instance profile of the role's name are absent | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**`EntityAlreadyExists` when the role or the policy is created**

A role or a policy of the same name is already in the account. IAM names are unique in an account. See section 3 of `docs/troubleshooting.md`.

**The role cannot be chosen for an EC2 instance**

The code creates no instance profile, and a role created through the API has none. See section 4 of `docs/troubleshooting.md`.

**A state backup file that listed resources the account did not have**

This happened in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- IAM roles, trust policies and permissions policies, and how the two kinds of policy differ
- Customer managed policies and attaching them to a role
- Proving permissions by policy simulation, without assuming the role
- Applying a saved plan so that what was reviewed is what is created
- Terraform lifecycle management (`init`, `plan`, `apply`, `destroy`)
- Verifying a cleanup resource by resource via the AWS CLI
