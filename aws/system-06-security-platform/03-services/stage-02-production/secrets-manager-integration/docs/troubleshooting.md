# Troubleshooting: Secrets Manager Integration

Sections 1 to 6 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### Terraform is older than `versions.tf` allows

**Source:** [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform), [Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)

**Symptom:** Terraform prints an error about the required version and exits without taking any action. The page gives no fixed message, so none is shown.

**Cause:** the installed Terraform does not meet `required_version = ">= 1.11.0"` in `versions.tf`. Older versions have no write-only arguments (`docs/design-decisions.md`, decision 11).

**Fix:**
```bash
terraform version
```
Install Terraform 1.11.0 or later, then run `terraform init -lockfile=readonly` again. Do not lower the constraint.

---

### A provider does not match the lock file

**Source:** [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init), [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)

**Symptom:** `terraform init -lockfile=readonly` stops with an error. The official pages give no fixed message for this case, so none is shown.

**Cause:** with `-lockfile=readonly`, Terraform does not change `.terraform.lock.hcl` and checks what it installs against the checksums recorded there. If none of them matches, it returns an error.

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

## 2. Creating the Secret

### `InvalidRequestException`: the name is scheduled for deletion

**Source:** [CreateSecret](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_CreateSecret.html), [Delete an AWS Secrets Manager secret](https://docs.aws.amazon.com/secretsmanager/latest/userguide/manage_delete-secret.html)

**Symptom:**

```
InvalidRequestException
```

**Cause:** one documented cause is that a secret of this name is scheduled for deletion. It was deleted with a recovery window, and it keeps its name until the window ends. With the default of this project, 0 days, a destroy leaves no such secret (`docs/design-decisions.md`, decision 4).

**Fix:**
1. See whether it is there:
   ```bash
   aws secretsmanager list-secrets --include-planned-deletion --filters Key=name,Values=tier2-secrets-manager-integration --query 'SecretList[].{Name:Name,DeletedDate:DeletedDate}' --output json
   ```
2. If its value is still needed, restore it and import it (section 6). If nobody needs it, delete it for good. **This cannot be taken back:**
   ```bash
   aws secretsmanager delete-secret --secret-id tier2-secrets-manager-integration-db-credentials --force-delete-without-recovery --query Name --output text
   ```

---

### `ResourceExistsException`

**Source:** [CreateSecret](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_CreateSecret.html), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:**

```
ResourceExistsException
```

**Cause:** the account already has a secret of that name in the Region. It can come from a second copy of this project, or from an apply whose state was lost.

**Fix:** if it belongs to this project, bring it into the state (section 6). If it belongs to a second copy, plan with another name:
```bash
aws secretsmanager describe-secret --secret-id tier2-secrets-manager-integration-db-credentials --query '{Name:Name,Tags:Tags}' --output json
terraform plan -var="project_name=<another-name>" -out=secrets-manager-integration-deployment-01.tfplan
```

---

### The name of the secret is not accepted

**Source:** [CreateSecret](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_CreateSecret.html)

**Symptom:**

```
InvalidParameterException
```

**Cause:** a name may have 1 to 512 characters: ASCII letters, digits and `/_+=.@-`. A name that ends in a hyphen and six characters is accepted and still a bad choice, because AWS adds a hyphen and six characters itself. `main.tf` adds `-db-credentials`, so the end of the name is safe whatever `project_name` says.

**Fix:** look for a space or another sign in `project_name`. The command prints nothing when the name is good:
```bash
printf '%s' "<your-project-name>" | grep -nE '[^A-Za-z0-9/_+=.@-]'
```

---

### The recovery window is refused

**Source:** [aws_secretsmanager_secret](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret)

**Symptom:** the plan stops at the variable `secret_recovery_window_days`, with the message `variables.tf` gives:

```
The recovery window is 0, or a number of days from 7 to 30.
```

**Cause:** the value is between 1 and 6, or above 30. The provider takes 0 for a deletion without recovery, or 7 to 30 days.

**Fix:**
```bash
terraform plan -var secret_recovery_window_days=7
```

---

## 3. The Password and the Write-Only Argument

### A new password does not reach the secret

**Source:** [Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only), [aws_secretsmanager_secret_version](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret_version)

**Symptom:** the plan says that nothing changes, although a new password is generated in every run, or although `db_username` was changed. There is no error message.

**Cause:** Terraform does not store the value of a write-only argument, so it cannot see that it changed. It acts only when `secret_string_wo_version` changes (`docs/design-decisions.md`, decision 2).

**Fix:** raise the number in `main.tf`, then plan and apply. Whoever uses the old password must take the new one:
```hcl
secret_string_wo_version = 2
```

---

### The ephemeral password is refused somewhere else

**Source:** [ephemeral block reference](https://developer.hashicorp.com/terraform/language/block/ephemeral)

**Symptom:** the plan stops with an error after a line was added that uses `ephemeral.random_password.db_password.result`. The page says that Terraform throws an error and gives no fixed message.

**Cause:** an ephemeral value may be used only in ephemeral places, such as a write-only argument. An output of the root module, a tag or an ordinary argument is none, because each would be stored.

**Fix:** do not work around it: the rule keeps the password out of the state. A consumer reads the secret at run time. For another resource in the same code, read it with an ephemeral block and hand it to a write-only argument:
```hcl
ephemeral "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret_version.db_credentials.secret_id
}
```

---

## 4. Reading the Secret

### `AccessDeniedException`

**Source:** [Troubleshooting AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/troubleshoot.html), [The difference between explicit and implicit denies](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_AccessPolicyLanguage_Interplay.html)

**Symptom:** the page calls it "Access denied", and the code of the error is the one below. The test fixture got this code because check B2 provoked it on purpose, with a request for a secret the role may not read (evidence section 3, block B2). It was not a fault of the build:

```
AccessDeniedException
```

**Cause:** no policy allows the action on this secret, or the request goes to another account or Region. This role may do one thing: `secretsmanager:GetSecretValue` on one ARN (`docs/design-decisions.md`, decision 6). Also `describe-secret` is refused with it.

**Fix:** see who asks, then let the simulator say what the role may do. Neither command shows the value:
```bash
aws sts get-caller-identity --query Arn --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/'
aws iam simulate-principal-policy --policy-source-arn "$(terraform output -raw consumer_role_arn)" --action-names secretsmanager:GetSecretValue --resource-arns "$(terraform output -raw secret_arn)" --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output text
```

---

### `ResourceNotFoundException`

**Source:** [GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html), [Troubleshooting AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/troubleshoot.html)

**Symptom:**

```
ResourceNotFoundException
```

**Cause:** Secrets Manager cannot find the secret. The name is wrong, or the request goes to another Region: this secret exists in the Region of `aws_region` only. A part of an ARN can also fail to match, so AWS recommends the complete ARN or the name.

**Fix:**
```bash
aws configure get region
aws secretsmanager describe-secret --region us-east-1 --secret-id "$(terraform output -raw secret_name)" --query Name --output text
```

---

### `InvalidRequestException` when the secret is read

**Source:** [GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html), [Delete an AWS Secrets Manager secret](https://docs.aws.amazon.com/secretsmanager/latest/userguide/manage_delete-secret.html)

**Symptom:**

```
InvalidRequestException
```

**Cause:** the secret is scheduled for deletion. From that moment nobody can read it, although it still exists.

**Fix:** if it was deleted with a recovery window and the window has not ended, restore it. With a window of 0 there is nothing to restore:
```bash
aws secretsmanager restore-secret --secret-id tier2-secrets-manager-integration-db-credentials --query Name --output text
```

---

### `DecryptionFailure`

**Source:** [GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html), [Secret encryption and decryption in AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/security-encryption.html)

**Symptom:**

```
DecryptionFailure
```

**Cause:** Secrets Manager cannot decrypt the value with its KMS key. With the AWS managed key of this project that is not to be expected. It becomes possible once `kms_key_id` names a key of your own, and that key is disabled or being deleted.

**Fix:** see which key the secret uses. `None` means the AWS managed key. For a key of your own, read its state and enable it again:
```bash
aws secretsmanager describe-secret --secret-id "$(terraform output -raw secret_name)" --query KmsKeyId --output text
aws kms describe-key --key-id <key-id> --query 'KeyMetadata.KeyState' --output text
```

---

### A change is not visible yet

**Source:** [Troubleshooting AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/troubleshoot.html), [Troubleshoot IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot.html)

**Symptom:** a permission or a value was changed a moment ago, and the old state still answers. There is no error message that says so.

**Cause:** Secrets Manager and IAM are distributed systems, and a change takes time to reach every part. An application that caches the value adds its own delay.

**Fix:** wait and ask again, as the startup script in `fixture.tf` does: up to 30 requests, 10 seconds apart. In deployment-01 the first one was enough (evidence section 3, block B1). To see the labels of the versions, and no value:
```bash
aws secretsmanager list-secret-version-ids --secret-id "$(terraform output -raw secret_name)" --query 'Versions[].VersionStages' --output json
```

---

## 5. The Role and the Test Instance

### `EntityAlreadyExists`

**Source:** [CreateRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_CreateRole.html), [aws_iam_instance_profile](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/iam_instance_profile)

**Symptom:**

```
EntityAlreadyExists
```

**Cause:** the account already has a role, a policy or an instance profile of that name. IAM names hold for the whole account, so a copy of this project in another Region meets the same names.

**Fix:** find what exists. Import it if it belongs to this project, or plan with another `project_name`:
```bash
aws iam get-role --role-name tier2-secrets-manager-integration-consumer-role --query 'Role.[RoleName,CreateDate]' --output text
aws iam get-instance-profile --instance-profile-name tier2-secrets-manager-integration-consumer-profile --query 'InstanceProfile.Roles[].RoleName' --output text
```

---

### The role cannot be passed to the instance

**Source:** [Grant permissions to attach an IAM role to an instance](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/permission-to-pass-iam-roles.html), [Grant a user permissions to pass a role to an AWS service](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_passrole.html)

**Symptom:** the launch of the instance is refused, while the secret and the role were created. The pages give no fixed message, so none is shown.

**Cause:** whoever launches an instance with a role needs the permission `iam:PassRole` for that role. Creating the role is another permission.

**Fix:** give the identity that runs Terraform this one permission, on this one role and not on all:
```json
{
  "Effect": "Allow",
  "Action": "iam:PassRole",
  "Resource": "arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-secrets-manager-integration-consumer-role"
}
```

---

### The instance does not reach Secrets Manager

**Source:** [Using an AWS Secrets Manager VPC endpoint](https://docs.aws.amazon.com/secretsmanager/latest/userguide/vpc-endpoint-overview.html), [Default VPCs](https://docs.aws.amazon.com/vpc/latest/userguide/default-vpc.html)

**Symptom:** the line `SECRET-FIXTURE` says `read=no-error-code` with 30 attempts, or does not come. There is no message from AWS, because the request never arrives.

**Cause:** the instance has no way to the endpoint: no public address, no route to an internet gateway, or no outbound rule for port 443.

**Fix:** read the outbound rule and the route of the default VPC. In a private subnet use an interface VPC endpoint in place of the internet:
```bash
aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-secrets-manager-integration-fixture-sg --query 'SecurityGroups[].IpPermissionsEgress[].[FromPort,ToPort,IpRanges[0].CidrIp]' --output text
aws ec2 describe-route-tables --filters Name=vpc-id,Values=<vpc-id> --query 'RouteTables[].Routes[].[DestinationCidrBlock,GatewayId]' --output text
```

---

## 6. Destroy and State

### The role cannot be deleted

**Source:** [DeleteRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_DeleteRole.html)

**Symptom:** the destroy stops at `aws_iam_role.secret_consumer`. The page says that the deletion fails and gives no fixed message here, so none is shown.

**Cause:** when a role is deleted through the API, its inline policies, its attached policies and its instance profiles must be removed first. Terraform removes what it created. What somebody added by hand is not in the state.

**Fix:** find what is attached, remove it, then destroy again:
```bash
aws iam list-attached-role-policies --role-name tier2-secrets-manager-integration-consumer-role --query 'AttachedPolicies[].PolicyName' --output text
aws iam list-instance-profiles-for-role --role-name tier2-secrets-manager-integration-consumer-role --query 'InstanceProfiles[].InstanceProfileName' --output text
terraform destroy
```

---

### The secret exists and the state does not list it

**Source:** [Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose), [aws_secretsmanager_secret](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret)

**Symptom:** a plan wants to create a secret that is already there. There is no error message until the apply.

**Cause:** the state file was lost, or an apply was ended while AWS was making the resource. Terraform knows only what its state maps to the code. The secret costs money until it is deleted.

**Fix:** import it by its ARN. The next apply then writes a version of its own, with a new password:
```hcl
import {
  to = aws_secretsmanager_secret.db_credentials
  id = "<secret-arn>"
}
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/secrets-manager-integration-deployment-01.txt`, sections 1 to 4). The four issues below were found on review of the earlier code before the deployment. They are taken from the private record of the build. The console view of the running resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

### The password stood in the state and in every saved plan

**Symptom:** on review, the earlier code made the password with an ordinary `random_password` and wrote it with `secret_string`. Terraform stores both, so the password of a secret made to hide it was readable in a local file.

**Cause:** both are ordinary arguments, and Terraform keeps every ordinary argument in its files. `versions.tf` also allowed Terraform versions that have no write-only arguments.

**Fix:** the password became ephemeral and is written with `secret_string_wo` (`docs/design-decisions.md`, decision 1), and the version constraints were raised (`docs/design-decisions.md`, decision 11). In deployment-01 neither the plan nor the state held it (evidence section 2, block I6). The count below must be 0:

```bash
terraform state list | grep -c random_password
```

---

### No instance could use the role

**Symptom:** the role trusted Amazon EC2, and nothing in the code could hand it to an instance. No check could have shown that the secret can be read.

**Cause:** the code had no instance profile. Why it was left out is not on record.

**Fix:** `aws_iam_instance_profile` was added to `main.tf` (`docs/design-decisions.md`, decision 7), and a test fixture, off by default, uses it (`docs/design-decisions.md`, decision 8). In deployment-01 the instance read the secret (evidence section 3, block B1).

```bash
aws iam list-instance-profiles-for-role --role-name "$(terraform output -raw consumer_role_name)" --query 'InstanceProfiles[].InstanceProfileName' --output text
```

---

### The policy allowed more than the consumer needs

**Symptom:** the policy named two actions, `secretsmanager:GetSecretValue` and `secretsmanager:DescribeSecret`, while the comment above it spoke of least privilege.

**Cause:** why the second action was added is not on record. Nothing in the project used it.

**Fix:** the second action was removed (`docs/design-decisions.md`, decision 6). The instance reads the secret without it (evidence section 2, block I4, and evidence section 3, block B1).

```bash
aws iam list-attached-role-policies --role-name "$(terraform output -raw consumer_role_name)" --query 'AttachedPolicies[].PolicyName' --output text
```

---

### The tags did not follow the repository's convention

**Symptom:** `provider.tf` wrote `ManagedBy` as `Terraform` with a capital letter and set a tag `Environment` that the convention does not have. No resource had a `Name`.

**Cause:** why the tags were written so is not on record.

**Fix:** the default tags are now `Project`, `Tier` and `ManagedBy`, and each taggable resource has a `Name` of its own (`docs/design-decisions.md`, decision 9). In deployment-01 all of them carried the tags (evidence section 2, block I5).

```bash
aws secretsmanager describe-secret --secret-id "$(terraform output -raw secret_name)" --query 'Tags' --output json
```
