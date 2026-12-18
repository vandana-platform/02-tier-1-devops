# Troubleshooting: IAM Role Baseline

Sections 1 to 7 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### `Unsupported Terraform Core version`

**Source:** [Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions), [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform)

**Symptom:**

```
Error: Unsupported Terraform Core version
```

**Cause:** the installed Terraform is older than `required_version = ">= 1.5.0"` in `versions.tf`. Terraform prints an error and exits without taking any action.

**Fix:**
```bash
terraform version
```
Install Terraform 1.5.0 or later, then run `terraform init -lockfile=readonly` again.

---

### Provider does not match the lock file

**Source:** [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init), [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)

**Symptom:** `terraform init -lockfile=readonly` stops with an error and installs nothing new. The official pages give no fixed message for this case, so none is shown.

**Cause:** with `-lockfile=readonly`, Terraform does not change `.terraform.lock.hcl` and checks what it installs against the checksums recorded there. A provider that differs from the record is refused.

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

## 2. AWS Permission Errors

### Access denied on an IAM action

**Source:** [Troubleshoot access denied error messages](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot_access-denied.html), [The difference between explicit and implicit denies](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_AccessPolicyLanguage_Interplay.html), [SimulatePrincipalPolicy](https://docs.aws.amazon.com/IAM/latest/APIReference/API_SimulatePrincipalPolicy.html)

**Symptom:** the apply or the destroy stops with an access denied error that names the IAM action. The message carries the caller's ARN and the resource, so it is not reproduced here.

**Cause:** the identity running Terraform is not allowed one of the IAM actions this module needs. An implicit denial means no statement allows the action; an explicit denial means a policy holds a Deny statement for it.

**Fix:**
1. See who the caller is, without printing the account ID:
   ```bash
   aws sts get-caller-identity --query 'Arn' --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/'
   ```
2. Ask IAM what the caller may do, read-only. Each action should come back `allowed`. The command takes the ARN of a user, a group or a role. If step 1 shows the ARN of an assumed-role session, use the ARN of the role itself, in the form `arn:aws:iam::<AWS_ACCOUNT_ID>:role/<role-name>`:
   ```bash
   aws iam simulate-principal-policy --policy-source-arn <caller-arn> --action-names iam:CreateRole iam:CreatePolicy iam:AttachRolePolicy iam:TagRole iam:TagPolicy iam:DetachRolePolicy iam:DeletePolicy iam:DeleteRole --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output text
   ```
3. For an implicit denial, attach a policy that allows the missing action. For an explicit denial, find the Deny statement first.

---

### The role cannot be passed to a service

**Source:** [Grant a user permissions to pass a role to an AWS service](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_passrole.html), [Grant permissions to attach an IAM role to an instance](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/permission-to-pass-iam-roles.html)

**Symptom:** an attempt to launch an instance with this role, or to attach the role to an instance, is denied on `iam:PassRole`. The official pages give no fixed message for this case, so none is shown.

**Cause:** to hand a role to a service, the caller needs the `iam:PassRole` permission for that role. Creating the role does not grant it. This module does not attach the role to anything, so the error appears only when someone goes on to use the role.

**Fix:** allow `iam:PassRole` for this one role, not for all roles:
```json
{
  "Effect": "Allow",
  "Action": "iam:PassRole",
  "Resource": "<role-arn>"
}
```

---

## 3. IAM Role and Policy Creation

### `EntityAlreadyExists`

**Source:** [CreateRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_CreateRole.html)

**Symptom:**

```
EntityAlreadyExists
```

**Cause:** the request tried to create a resource that already exists. A role named `ec2-baseline-role` or a policy named `ec2-read-only-policy` is already in the account, for example from an earlier apply whose state was lost.

**Fix:**
1. See what is there:
   ```bash
   aws iam get-role --role-name ec2-baseline-role --query 'Role.{Name:RoleName,Created:CreateDate}' --output json
   aws iam list-policies --scope Local --query "Policies[?PolicyName=='ec2-read-only-policy'].[PolicyName,AttachmentCount]" --output text
   ```
2. If it belongs to something else, apply under other names:
   ```bash
   terraform plan -var="role_name=ec2-baseline-role-2" -var="policy_name=ec2-read-only-policy-2" -out=iam-role-baseline-deployment-01.tfplan
   ```

---

### `MalformedPolicyDocument`

**Source:** [CreateRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_CreateRole.html)

**Symptom:**

```
MalformedPolicyDocument
```

**Cause:** the policy document was malformed; the error message describes the specific error. In this module that can only follow an edit of the trust policy or of the policy document in `main.tf`: the committed documents were accepted in deployment-01 (evidence section 1, block APPLY).

**Fix:**
1. Compare the documents with the committed ones:
   ```bash
   git diff -- main.tf
   ```
2. Check the syntax locally, then plan again:
   ```bash
   terraform validate
   ```

---

### `LimitExceeded`

**Source:** [CreateRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_CreateRole.html), [IAM and AWS STS quotas](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_iam-quotas.html)

**Symptom:**

```
LimitExceeded
```

**Cause:** the request would create resources beyond the account's limits; the error message describes the limit. The default quotas are 1000 roles and 1500 customer managed policies in an account.

**Fix:**
```bash
aws iam get-account-summary --query 'SummaryMap.{Roles:Roles,RolesQuota:RolesQuota,Policies:Policies,PoliciesQuota:PoliciesQuota}' --output json
```
Delete roles or policies that are no longer needed, or request a higher quota.

---

## 4. Using the Role with Amazon EC2

### The role is not offered when launching an instance

**Source:** [Troubleshoot IAM and Amazon EC2](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot_iam-ec2.html), [Use instance profiles](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-ec2_instance-profiles.html)

**Symptom:** the role does not appear in the IAM role list of the Amazon EC2 console. There is no error.

**Cause:** that list is a list of instance profile names. The console creates an instance profile for a role made there, but a role created through the API has none until one is created and the role is added to it. This module creates the role through the API and no instance profile (`docs/design-decisions.md`, decision 10).

**Fix:**
1. Confirm that the role is in no instance profile:
   ```bash
   aws iam list-instance-profiles-for-role --role-name ec2-baseline-role --query 'InstanceProfiles[].InstanceProfileName' --output json
   ```
2. Add the instance profile to the code, not by hand, so that the destroy removes it:
   ```hcl
   resource "aws_iam_instance_profile" "ec2_profile" {
     name = var.role_name
     role = aws_iam_role.ec2_role.name
   }
   ```

---

### A narrower resource makes the describe actions fail

**Source:** [Identity-based policies for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-policies-for-amazon-ec2.html), [Troubleshoot IAM policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot_policies.html)

**Symptom:** after the policy's resource was changed from `*` to specific ARNs, describe calls made with the role are denied. The official pages give no fixed message for this case, so none is shown.

**Cause:** the describe actions of Amazon EC2 do not support resource-level permissions. A statement for an action without resource-level permissions must use the wildcard in its resource element (`docs/design-decisions.md`, decision 5).

**Fix:**
1. Read the document that is in force:
   ```bash
   aws iam get-policy-version --policy-arn <policy-arn> --version-id <version-id> --query 'PolicyVersion.Document' --output json
   ```
2. Put the wildcard back in `main.tf` and apply:
   ```hcl
   Resource = "*"
   ```

---

## 5. Verification

### A change is not visible yet

**Source:** [Troubleshoot IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot.html)

**Symptom:** directly after the apply or the destroy, a read does not yet show the change: a role just created is not found, or a role just deleted is still returned. There is no error message of its own.

**Cause:** the page lists this case as "Changes that I make are not always immediately visible" and advises verifying that a change has been propagated before work depends on it.

**Fix:** read again after a short wait before drawing a conclusion. Do not create or delete anything by hand in between:
```bash
aws iam get-role --role-name ec2-baseline-role --query 'Role.RoleName' --output text
```
To see the role and the policy in the console, follow step 7 of `docs/setup-guide.md`, Via AWS Console.

---

### A simulation and a live call disagree

**Source:** [IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html), [SimulatePrincipalPolicy](https://docs.aws.amazon.com/IAM/latest/APIReference/API_SimulatePrincipalPolicy.html)

**Symptom:** `simulate-principal-policy` answers `allowed` for an action that is then denied in use, or the other way round. There is no error.

**Cause:** the simulator does not perform the operation; it only evaluates the policies it is given. AWS states that its results can differ from the live environment and recommends checking against it.

**Fix:**
1. Read the decision the simulator gives:
   ```bash
   aws iam simulate-principal-policy --policy-source-arn <role-arn> --action-names ec2:DescribeInstances --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output text
   ```
2. Where the role is in real use, confirm with the live call itself, made with the role's credentials.

---

## 6. Destroy and Cleanup

### The role or the policy cannot be deleted

**Source:** [DeleteRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_DeleteRole.html), [Delete roles or instance profiles](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_manage_delete.html)

**Symptom:** `terraform destroy` fails on the role. The official pages say the deletion fails and give no fixed message here, so none is shown.

**Cause:** when a role is deleted through the API, what is attached to it must be removed first: inline policies, attached managed policies and instance profiles. Terraform removes the attachment it created. Anything added by hand, such as a second policy or an instance profile, is not in the state and blocks the deletion.

**Fix:**
1. List what is still on the role:
   ```bash
   aws iam list-attached-role-policies --role-name ec2-baseline-role --query 'AttachedPolicies[].PolicyName' --output json
   aws iam list-role-policies --role-name ec2-baseline-role --query PolicyNames --output json
   aws iam list-instance-profiles-for-role --role-name ec2-baseline-role --query 'InstanceProfiles[].InstanceProfileName' --output json
   ```
2. Remove what the code did not create, then destroy again:
   ```bash
   terraform destroy
   ```

---

## 7. Terraform State Problems

### `Error acquiring the state lock`

**Source:** [State: Locking](https://developer.hashicorp.com/terraform/language/state/locking), [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)

**Symptom:**

```
Error: Error acquiring the state lock
```

**Cause:** another Terraform command holds the lock on the state, or one stopped without releasing it. If locking fails, Terraform does not continue.

**Fix:** confirm that no other Terraform command is running in this folder, then release the lock with the ID Terraform printed:
```bash
terraform force-unlock <lock-id>
```

---

### Saved plan no longer matches the state

**Source:** [Apply Terraform configuration](https://developer.hashicorp.com/terraform/tutorials/cli/apply)

**Symptom:** the apply of a saved plan is refused after the state changed. The exact output is in the linked tutorial and is not copied here.

**Cause:** a saved plan describes changes against the state it was made from. Any command that writes the state afterwards makes the plan out of date.

**Fix:** plan again, review, and apply the new file:
```bash
terraform plan -out=iam-role-baseline-deployment-01.tfplan
terraform show -no-color iam-role-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
terraform apply iam-role-baseline-deployment-01.tfplan
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/iam-role-baseline-deployment-01.txt`, sections 1 to 4). The issues below happened before the deployment and are taken from the private record of the build.

### A state backup file listed resources the account did not have

**Symptom:** before anything was planned, the folder held a `terraform.tfstate` with no resource and a `terraform.tfstate.backup` with three resource blocks. A read of the account showed that the role, the policy and an instance profile of the role's name did not exist.

**Cause:** the files were left from an earlier apply and destroy, made before this build. The backup file is the state as it was before the last command that wrote it, so it still described resources that had since been destroyed.

**Fix:** the backup file was moved out of the folder to a private place, checked by checksum, before the plan was made. The plan then showed 3 to add against an empty state, which is the plan that was applied.

```bash
terraform state list
```

---

### The resources carried no tags

**Symptom:** on review against the repository's reference project, the role and the policy declared no tags at all, so nothing identified them as this project's.

**Cause:** the code was written before the tagging convention existed: `provider.tf` had no `default_tags` and `main.tf` no `tags`.

**Fix:** `default_tags` with `Project`, `Tier` and `ManagedBy` was added to `provider.tf`, the variable `project_name` to `variables.tf`, and a `Name` tag to the role and to the policy in `main.tf`. The deployment showed the four tags on both (evidence section 2, block I4).

```bash
aws iam list-role-tags --role-name ec2-baseline-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```
