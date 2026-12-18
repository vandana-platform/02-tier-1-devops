# Setup Guide: IAM Role Baseline

Step-by-step instructions to deploy, verify, and tear down the IAM Role Baseline using Terraform.

This module provisions an IAM role that only the Amazon EC2 service can assume, a customer managed policy with read-only EC2 permissions, and the attachment between them. It demonstrates how a baseline identity is managed as Infrastructure as Code as part of the Security Platform foundation.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/iam-role-baseline-deployment-01.txt` and followed by its source. The account ID is masked as `<AWS_ACCOUNT_ID>`, also inside an ARN; the names of the role and the policy are the code's own and are shown. In your account the ARNs carry your own account ID; the names stay the same unless you change the variables. The deployment's scripts added `-input=false` and `-no-color` to the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| Permissions | Create, read, tag and delete in IAM: roles, customer managed policies and their versions, and attaching and detaching a policy on a role. For the checks also listing instance profiles of a role and simulating a principal's policies |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-06-security-platform/06-security/stage-01-foundation/iam-role-baseline
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active before proceeding:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
```

> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat. Use a named profile; do not export access keys into the shell.

---

## 3. Initialize Terraform

Downloads the AWS provider at the version the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: iam-role-baseline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 1, block VERSIONS.*
<!-- /evidence -->

---

## 4. Validate the Configuration

Checks formatting, syntax and internal consistency without contacting AWS:

```bash
terraform fmt -check
terraform validate
```

---

## 5. Review the Execution Plan

Saves the plan to a file, so that what you review is exactly what is applied:

```bash
terraform plan -out=iam-role-baseline-deployment-01.tfplan
terraform show -no-color iam-role-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **3 to add**: the role, the policy and the attachment. Read the two policy documents in the plan before you go on: who may assume the role, and what the policy allows.

> A saved plan can hold sensitive values and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because the plan was already reviewed:

```bash
terraform apply iam-role-baseline-deployment-01.tfplan
```

Expected output:

<!-- evidence: iam-role-baseline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color iam-role-baseline-deployment-01.tfplan
Apply complete! Resources: 3 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 3, from terraform state list:
  aws_iam_policy.ec2_read_policy
  aws_iam_role.ec2_role
  aws_iam_role_policy_attachment.attach_policy
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> From this moment the role exists in the whole account: IAM is available globally and its resources are not specific to a Region ([Resilience in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/disaster-recovery-resiliency.html), [Global services](https://docs.aws.amazon.com/whitepapers/latest/aws-fault-isolation-boundaries/global-services.html)). Nothing is charged for it, but go on to step 10 in the same sitting.

---

## 7. Verify the Role and the Policy in AWS

### Via AWS CLI

The role and its trust policy:

```bash
aws iam get-role --role-name ec2-baseline-role --query 'Role.{Name:RoleName,Path:Path,Trust:AssumeRolePolicyDocument}' --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 2 block I1 -->
```text
$ aws iam get-role --role-name ec2-baseline-role --query 'Role.{Name:RoleName,Path:Path,Trust:AssumeRolePolicyDocument}' --output json
{
    "Name": "ec2-baseline-role",
    "Path": "/",
    "Trust": {
        "Version": "2012-10-17",
        "Statement": [
            {
                "Effect": "Allow",
                "Principal": {
                    "Service": "ec2.amazonaws.com"
                },
                "Action": "sts:AssumeRole"
            }
        ]
    }
}
result: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The policy, then the document of its default version. Take the policy ARN from `terraform output -raw policy_arn`:

```bash
aws iam get-policy --policy-arn <policy-arn> --query 'Policy.{Name:PolicyName,Path:Path,DefaultVersion:DefaultVersionId,Attachments:AttachmentCount}' --output json
aws iam get-policy-version --policy-arn <policy-arn> --version-id v1 --query 'PolicyVersion.{Version:VersionId,Default:IsDefaultVersion,Document:Document}' --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 2 block I2 -->
```text
$ aws iam get-policy --policy-arn arn:aws:iam::<AWS_ACCOUNT_ID>:policy/ec2-read-only-policy --query 'Policy.{Name:PolicyName,Path:Path,DefaultVersion:DefaultVersionId,Attachments:AttachmentCount}' --output json
{
    "Name": "ec2-read-only-policy",
    "Path": "/",
    "DefaultVersion": "v1",
    "Attachments": 1
}
$ aws iam get-policy-version --policy-arn arn:aws:iam::<AWS_ACCOUNT_ID>:policy/ec2-read-only-policy --version-id v1 --query 'PolicyVersion.{Version:VersionId,Default:IsDefaultVersion,Document:Document}' --output json
{
    "Version": "v1",
    "Default": true,
    "Document": {
        "Statement": [
            {
                "Action": [
                    "ec2:Describe*"
                ],
                "Effect": "Allow",
                "Resource": "*"
            }
        ],
        "Version": "2012-10-17"
    }
}
result: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The policies attached to the role, and its inline policies, of which there are none:

```bash
aws iam list-attached-role-policies --role-name ec2-baseline-role --query 'AttachedPolicies[].PolicyName' --output json
aws iam list-role-policies --role-name ec2-baseline-role --query PolicyNames --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 2 block I3 -->
```text
$ aws iam list-attached-role-policies --role-name ec2-baseline-role --query 'AttachedPolicies[].PolicyName' --output json
[
    "ec2-read-only-policy"
]
$ aws iam list-role-policies --role-name ec2-baseline-role --query PolicyNames --output json
[]
result: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The tags of the role and of the policy, sorted by key:

```bash
aws iam list-role-tags --role-name ec2-baseline-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws iam list-policy-tags --policy-arn <policy-arn> --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 2 block I4 -->
```text
$ aws iam list-role-tags --role-name ec2-baseline-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "ec2-baseline-role"
    ],
    [
        "Project",
        "tier2-iam-role-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-policy-tags --policy-arn arn:aws:iam::<AWS_ACCOUNT_ID>:policy/ec2-read-only-policy --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "ec2-read-only-policy"
    ],
    [
        "Project",
        "tier2-iam-role-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
result: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The instance profiles that hold the role. The code creates none, so the list is empty:

```bash
aws iam list-instance-profiles-for-role --role-name ec2-baseline-role --query 'InstanceProfiles[].InstanceProfileName' --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 2 block I5 -->
```text
$ aws iam list-instance-profiles-for-role --role-name ec2-baseline-role --query 'InstanceProfiles[].InstanceProfileName' --output json
[]
result: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each value was confirmed by the repository owner. They are a reader's guide; the evidence is the CLI checks.

1. Open the IAM console and choose **Roles**. Search for `ec2-baseline-role`: the role is listed.
2. Open the role and choose the **Trust relationships** tab. The trust policy shows `"Service": "ec2.amazonaws.com"`.
3. Choose the **Permissions** tab. **Permissions policies (1)** lists `ec2-read-only-policy`, type **Customer managed**, attached entities 1. Below it, **Permissions boundary (not set)**.
4. Choose the **Tags** tab. **Tags (4)** shows `Name` = `ec2-baseline-role`, `Tier` = `tier2`, `ManagedBy` = `terraform` and `Project` = `tier2-iam-role-baseline`.
5. Choose **Policies**, search for `ec2-read-only-policy` and open it. The JSON of its permissions shows the action `ec2:Describe*`, the effect `Allow` and the resource `*`.

The attachment has no page of its own: it is the entry of step 3. The tags of the policy were not looked at in the console; CLI check I4 shows them.

### Via Terraform Output

```bash
terraform output
```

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

## 8. Prove the Behavior

The role has no instance profile, so nothing can assume it and call AWS with it. Its behavior is proven with the IAM policy simulator, which evaluates the role's policies without sending a real request to any service ([IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)). Take the role ARN from `terraform output -raw iam_role_arn`.

B1 proves that the policy grants what it says: two EC2 describe actions come back `allowed`.

```bash
aws iam simulate-principal-policy --policy-source-arn <role-arn> --action-names ec2:DescribeInstances ec2:DescribeVpcs --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 3 block B1 -->
```text
$ aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::<AWS_ACCOUNT_ID>:role/ec2-baseline-role --action-names ec2:DescribeInstances ec2:DescribeVpcs --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output json
[
    [
        "ec2:DescribeInstances",
        "allowed"
    ],
    [
        "ec2:DescribeVpcs",
        "allowed"
    ]
]
policy simulation of the role's policies; not a live call made by an instance
result of B1: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

B2 proves that it grants nothing more: two EC2 write actions and one action each of two other services come back `implicitDeny`, which means no statement allows them. An `explicitDeny` would fail the check, because this project declares no deny.

```bash
aws iam simulate-principal-policy --policy-source-arn <role-arn> --action-names ec2:RunInstances ec2:TerminateInstances s3:ListAllMyBuckets iam:CreateUser --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 3 block B2 -->
```text
$ aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::<AWS_ACCOUNT_ID>:role/ec2-baseline-role --action-names ec2:RunInstances ec2:TerminateInstances s3:ListAllMyBuckets iam:CreateUser --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output json
[
    [
        "ec2:RunInstances",
        "implicitDeny"
    ],
    [
        "ec2:TerminateInstances",
        "implicitDeny"
    ],
    [
        "s3:ListAllMyBuckets",
        "implicitDeny"
    ],
    [
        "iam:CreateUser",
        "implicitDeny"
    ]
]
policy simulation of the role's policies; not a live call made by an instance
result of B2: PASS
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

> A simulation is not a live call. AWS notes that simulator results can differ from the live environment and recommends checking against it ([SimulatePrincipalPolicy](https://docs.aws.amazon.com/IAM/latest/APIReference/API_SimulatePrincipalPolicy.html)). Without an instance profile there is no live call to make here.

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see 3 addresses. The list the state held in deployment-01, read directly after the apply, is in the output of step 6; the list read directly before the destroy is in the output of step 10.

---

## 10. Destroy the Infrastructure

Removes the attachment, the policy and the role:

```bash
terraform destroy
```

Expected output:

<!-- evidence: iam-role-baseline-deployment-01.txt section 4 block DESTROY -->
```text
$ terraform destroy -input=false -no-color -auto-approve
Destroy complete! Resources: 3 destroyed.
the destroy script ran this command after a typed yes given to the script
resource addresses in the state directly before the destroy, 3, from terraform state list:
  aws_iam_policy.ec2_read_policy
  aws_iam_role.ec2_role
  aws_iam_role_policy_attachment.attach_policy
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left, name by name. The first, third and fourth command must end with the error code `NoSuchEntity`; the second must return 0:

```bash
aws iam get-role --role-name ec2-baseline-role --query Role.RoleName --output json
aws iam list-policies --scope Local --query "length(Policies[?PolicyName=='ec2-read-only-policy'])" --output json
aws iam list-policy-versions --policy-arn <policy-arn> --query 'length(Versions)' --output json
aws iam get-instance-profile --instance-profile-name ec2-baseline-role --query InstanceProfile.InstanceProfileName --output json
```

<!-- evidence: iam-role-baseline-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy
role ec2-baseline-role: absent
customer managed policy ec2-read-only-policy: absent
versions of the policy ec2-read-only-policy: absent
instance profile ec2-baseline-role: absent
the local state lists no resource: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent at the first read and were repeated until they were: none
result of the cleanup: PASS, nothing of this deployment is left
```
*Source: `docs/evidence/iam-role-baseline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> The instance profile check is there because the console creates an instance profile of the same name when a role for Amazon EC2 is created there ([Use instance profiles](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-ec2_instance-profiles.html)). This code creates none, and none was found.

**Cost control:** this project has no cost to control. IAM is offered at no additional charge ([AWS IAM FAQs](https://aws.amazon.com/iam/faqs/)), and the code creates nothing else. The reason to destroy in the same sitting is security, not cost: an unused role is an identity nobody watches.

---

## Optional: Other Names or Region

All variables can be overridden with the `-var` flag:

```bash
terraform plan \
  -var="role_name=ec2-baseline-role-dev" \
  -var="policy_name=ec2-read-only-policy-dev" \
  -var="project_name=tier2-iam-role-baseline-dev"
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
role_name    = "ec2-baseline-role-dev"
policy_name  = "ec2-read-only-policy-dev"
project_name = "tier2-iam-role-baseline-dev"
```

The checks of steps 7, 8 and 10 use the default names; change them if you change `role_name` or `policy_name`.
