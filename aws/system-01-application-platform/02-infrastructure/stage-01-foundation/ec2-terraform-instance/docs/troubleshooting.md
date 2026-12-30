# Troubleshooting: EC2 Terraform Instance

Sections 1 to 7 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### Terraform is older than `versions.tf` allows

**Source:** [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform)

**Symptom:** Terraform prints an error about the required version and exits without taking any action. The page gives no fixed message, so none is shown.

**Cause:** the installed Terraform does not meet `required_version = ">= 1.5.0"` in `versions.tf`.

**Fix:**
```bash
terraform version
```
Install Terraform 1.5.0 or later, then run `terraform init -lockfile=readonly` again.

---

### Provider does not match the lock file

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

## 2. AWS Permission Errors

### `UnauthorizedOperation`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [Troubleshoot Amazon EC2 instance launch issues](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshooting-launch.html)

**Symptom:**

```
You are not authorized to perform this operation.
```

The full message can carry the caller's ARN, so it is not reproduced here.

**Cause:** the identity that runs Terraform lacks a permission the call needs. For a launch that is `ec2:RunInstances`, among others.

**Fix:**
1. See who the caller is, without printing the account ID:
   ```bash
   aws sts get-caller-identity --query 'Arn' --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/'
   ```
2. If the message holds an encoded part, decode it to see which action was refused. The answer can hold ARNs, so do not share it:
   ```bash
   aws sts decode-authorization-message --encoded-message <encoded-message> --query DecodedMessage --output text
   ```
3. Allow the missing action. The kinds of permission this module needs are in the Prerequisites of `docs/setup-guide.md`.

---

### `RequestExpired`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)

**Symptom:**

```
RequestExpired
```

**Cause:** the credentials are temporary and have expired, or the clock of the machine is more than 15 minutes off.

**Fix:** compare the clock, sign in again for the profile, then check the account before anything else:
```bash
date -u
aws sts get-caller-identity --query Account --output text
```

---

## 3. The Default VPC

### The plan finds no default VPC

**Source:** [aws_vpc](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/vpc), [Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)

**Symptom:** the plan stops at `data.aws_vpc.default`. The pages give no fixed message, so none is shown.

**Cause:** the Region has no default VPC. `main.tf` reads it and does not create it (`docs/design-decisions.md`, decision 1).

**Fix:**
1. See whether there is one:
   ```bash
   aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[].VpcId' --output json
   ```
2. If the list is empty, make one, then plan again:
   ```bash
   aws ec2 create-default-vpc --query Vpc.VpcId --output text
   ```

---

### `DefaultVpcAlreadyExists`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)

**Symptom:**

```
DefaultVpcAlreadyExists
```

**Cause:** the Region already has a default VPC, and it can have only one. If the plan still finds none, the AWS CLI and Terraform look at different Regions or accounts.

**Fix:** compare the Region of both. Terraform takes its Region from `aws_region` in `variables.tf`:
```bash
aws configure list
aws ec2 describe-vpcs --region us-east-1 --filters Name=is-default,Values=true --query 'Vpcs[].VpcId' --output json
```

---

## 4. The Image and the Launch

### No image matches the filter

**Source:** [aws_ami](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/ami)

**Symptom:** the plan stops at `data.aws_ami.amazon_linux`. The page says that Terraform fails when the search does not give a single match, and gives no fixed message.

**Cause:** no image of the owner `amazon` has a name of the form in `main.tf`. Deprecated images are left out by default, so a pattern for a kernel line that gets no more releases stops matching after a while.

**Fix:** see what exists, then correct the pattern in `main.tf`:
```bash
aws ec2 describe-images --owners amazon --filters 'Name=name,Values=al2023-ami-2023.*-x86_64' --query 'sort_by(Images,&CreationDate)[-5:].[Name,CreationDate]' --output text
```

---

### `Unsupported`

**Source:** [Troubleshoot Amazon EC2 instance launch issues](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshooting-launch.html)

**Symptom:**

```
The requested configuration is currently not supported. Please check the documentation for supported configurations.
```

**Cause:** the instance type is not offered in the zone EC2 picked. The code names no subnet, so it does not choose the zone (`docs/design-decisions.md`, decision 1).

**Fix:**
1. See which zones offer the type:
   ```bash
   aws ec2 describe-instance-type-offerings --location-type availability-zone --filters Name=instance-type,Values=t3.micro --query 'sort_by(InstanceTypeOfferings,&Location)[].Location' --output json
   ```
2. Remove what the failed apply left, then plan and apply again, or give the instance the `subnet_id` of a default subnet in one of those zones:
   ```bash
   terraform destroy
   ```

---

### `InsufficientInstanceCapacity`

**Source:** [Troubleshoot Amazon EC2 instance launch issues](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshooting-launch.html)

**Symptom:**

```
InsufficientInstanceCapacity
```

**Cause:** AWS does not have enough capacity at the moment for this type in the zone of the request.

**Fix:** the page advises to wait a few minutes, to name no zone, or to take another type. The code names no zone already. Terraform may keep trying for a long time without a message; stop it once with Ctrl+C and let it finish, then see what exists:
```bash
terraform state list
aws ec2 describe-instances --filters Name=tag:Project,Values=tier2-ec2-terraform-instance --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output text
```
An instance that the second command shows and the first does not has to be imported or terminated by its ID (section 7).

---

### `InstanceLimitExceeded`

**Source:** [Troubleshoot Amazon EC2 instance launch issues](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshooting-launch.html), [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)

**Symptom:**

```
InstanceLimitExceeded
```

**Cause:** the account has reached the number of instances it may run in the Region.

**Fix:** see what is running. Terminate what is not needed, or ask for a higher quota:
```bash
aws ec2 describe-instances --filters Name=instance-state-name,Values=running --query 'Reservations[].Instances[].[InstanceId,InstanceType]' --output text
```

---

### The instance goes from `pending` to `terminated`

**Source:** [Troubleshoot Amazon EC2 instance launch issues](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshooting-launch.html)

**Symptom:** the launch is accepted, and the instance is `terminated` shortly after.

**Cause:** among the reasons the page gives, two concern this module: the caller may not use the AWS KMS key of the encrypted root volume, or the limit for EBS volumes is reached.

**Fix:** read the reason, then give the caller access to the key, or free volumes:
```bash
aws ec2 describe-instances --instance-ids <instance-id> --query 'Reservations[0].Instances[0].StateReason' --output json
```

---

## 5. The Running Instance

### A status check fails

**Source:** [Status checks for Amazon EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/monitoring-system-instance-status-check.html)

**Symptom:** `SystemStatus` or `InstanceStatus` is not `ok`, minutes after the launch.

**Cause:** a failed system check is a problem on the side of AWS, such as lost power or network of the host. A failed instance check is a problem of the instance itself, such as a wrong startup configuration, exhausted memory or a damaged file system.

**Fix:**
1. See which one it is:
   ```bash
   aws ec2 describe-instance-status --instance-ids <instance-id> --query 'InstanceStatuses[0].{System:SystemStatus.Status,Instance:InstanceStatus.Status,Ebs:AttachedEbsStatus.Status}' --output json
   ```
2. For a system check, wait, or stop and start the instance, which usually moves it to another host. For an instance check on this module, replace the instance: it holds no data.
   ```bash
   terraform apply -replace=aws_instance.ec2_instance
   ```

---

### A connection to the instance times out

**Source:** [Infrastructure security in Amazon VPC](https://docs.aws.amazon.com/vpc/latest/userguide/infrastructure-security.html), [Amazon EC2 security groups for your EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-security-groups.html)

**Symptom:** `ssh` or any other client gets no answer from the public address. There is no message from AWS.

**Cause:** this is how the module is built. The security group has no inbound rule, a security group has allow rules only, and what no rule allows does not reach the instance (`docs/design-decisions.md`, decision 2). There is no key pair either.

**Fix:** read the console output for what the instance reports. If a shell is really needed, use Session Manager, which needs an instance role and no inbound port:
```bash
aws ec2 describe-security-groups --group-ids <group-id> --query 'SecurityGroups[0].IpPermissions' --output json
aws ec2 get-console-output --instance-id <instance-id> --latest --query Output --output text | grep -o 'EC2-STARTUP-CHECK.*'
```

---

### A changed startup script does not run

**Source:** [Run commands when you launch an EC2 instance with user data input](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html), [aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)

**Symptom:** `user_data` in `main.tf` was changed and applied, and the console shows no new line. There is no error.

**Cause:** the provider stops and starts the instance for such a change and does not replace it, and on Linux a user data script runs only at the first launch.

**Fix:** replace the instance. The new one has a new ID and a new public address:
```bash
terraform apply -replace=aws_instance.ec2_instance
```
Where that should happen by itself, set `user_data_replace_on_change = true` in `main.tf`.

---

## 6. The Security Group

### `InvalidGroup.Duplicate`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:**

```
InvalidGroup.Duplicate
```

**Cause:** the VPC already has a security group of that name, for example from an apply whose state was lost, or from a second copy of this project.

**Fix:**
1. Find it:
   ```bash
   aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-ec2-terraform-instance-sg --query 'SecurityGroups[].[GroupId,VpcId]' --output text
   ```
2. If it belongs to this project, bring it into the state rather than creating it again:
   ```hcl
   import {
     to = aws_security_group.ec2_security_group
     id = "<group-id>"
   }
   ```
3. If it belongs to a second copy, plan with another name:
   ```bash
   terraform plan -var="project_name=<another-name>" -out=ec2-terraform-instance-deployment-01.tfplan
   ```

---

### `DependencyViolation` at the destroy

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)

**Symptom:**

```
DependencyViolation
```

**Cause:** something still uses the security group: another instance, a network interface, or a rule of another group. AWS does not delete a group that is in use.

**Fix:** find the user of the group, remove it from there, then destroy again:
```bash
aws ec2 describe-network-interfaces --filters Name=group-id,Values=<group-id> --query 'NetworkInterfaces[].[NetworkInterfaceId,Attachment.InstanceId,Description]' --output text
terraform destroy
```

---

## 7. Terraform State and Plan

### The state is locked

**Source:** [State: Locking](https://developer.hashicorp.com/terraform/language/state/locking)

**Symptom:** Terraform cannot acquire the lock on the state and does not continue. The page gives no fixed message, so none is shown.

**Cause:** another Terraform command holds the lock on the state, or one stopped without releasing it.

**Fix:** confirm that no other Terraform command is running in this folder, then release the lock by its ID, which the command requires. HashiCorp warns to unlock only your own lock:
```bash
terraform force-unlock <lock-id>
```

---

### The instance exists and the state does not list it

**Source:** [Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose), [import block reference](https://developer.hashicorp.com/terraform/language/block/import), [aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)

**Symptom:** a plan wants to create an instance that is already running. There is no error message.

**Cause:** the state file was lost, or an apply was ended while AWS was launching the instance. Terraform knows only what its state maps to the code.

**Fix:**
1. Find it by its tag:
   ```bash
   aws ec2 describe-instances --filters Name=tag:Project,Values=tier2-ec2-terraform-instance Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
   ```
2. Import it, then destroy it with the rest. This instance holds no data, so there is no reason to keep it:
   ```hcl
   import {
     to = aws_instance.ec2_instance
     id = "<instance-id>"
   }
   ```

---

### A plan changes the instance although the code did not change

**Source:** [aws_ami](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/ami)

**Symptom:** a later plan of an unchanged folder shows another value for `ami`. There is no error message.

**Cause:** Amazon has published a newer image, and `most_recent` in `main.tf` picks it (`docs/design-decisions.md`, decision 3).

**Fix:** read in the plan what would happen to the instance. If it is to stay as it is, do not apply, and pass the image in as a variable. See which image runs now:
```bash
aws ec2 describe-instances --instance-ids <instance-id> --query 'Reservations[0].Instances[0].ImageId' --output text
terraform plan -out=ec2-terraform-instance-deployment-01.tfplan
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/ec2-terraform-instance-deployment-01.txt`, sections 1 to 4). The five issues below were found on review of the code, the documents and the account before the deployment. They are taken from the private record of the build. The console view of the running instance is in step 7 of `docs/setup-guide.md`, Via AWS Console.

### The Region had no default VPC

**Symptom:** on a read of the account before the deployment, `us-east-1` held no VPC at all. The code named no VPC and no subnet, and its documents said that a default VPC is present in every Region and account.

**Cause:** why the Region had none is not on record. The code relied on one without naming it, so nothing in the folder said that it was needed.

**Fix:** a default VPC was made with one call outside Terraform, and the data source `aws_vpc.default` was added to `main.tf`, so that a missing one now stops the plan (`docs/design-decisions.md`, decision 1). In deployment-01 the instance ran in it (evidence section 2, block I1).

```bash
aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[].VpcId' --output json
```

---

### The image was a fixed ID of an unsupported system

**Symptom:** `main.tf` held the literal ID of an Amazon Linux 2 image. On a read of that image it was still available and already deprecated.

**Cause:** a fixed ID does not follow new releases, and nothing in the code said how old the image was.

**Fix:** the data source `aws_ami.amazon_linux` finds the newest Amazon Linux 2023 image with kernel 6.18 (`docs/design-decisions.md`, decision 3). The deployment ran on it (evidence section 2, block I2).

```bash
aws ec2 describe-images --image-ids <image-id> --query 'Images[0].[Name,State,DeprecationTime]' --output text
```

---

### Port 22 was open to every address and no check used it

**Symptom:** on review, the security group allowed port 22 from `0.0.0.0/0`, while the instance had no key pair. No step of the project needed the port.

**Cause:** why the rule was written so is not on record.

**Fix:** the inbound rule was removed and written as `ingress = []` (`docs/design-decisions.md`, decision 2). The behavior is now proven by a console line and a connection attempt that gets no answer (evidence section 3, blocks B2 and B3).

```bash
aws ec2 describe-security-groups --group-ids <group-id> --query 'SecurityGroups[0].IpPermissions' --output json
```

---

### The documents named things the code did not have

**Symptom:** on review, the interview document described a security group `web_sg` and an instance type `t2.micro`, and the troubleshooting document an instance `app_server` and an output `instance_public_ip`. None of them was in the code.

**Cause:** why the documents and the code differed is not on record.

**Fix:** the six documents were written again from the code and the evidence file. The state of deployment-01 lists the two resources by their real addresses (evidence section 1, block APPLY).

```bash
terraform state list
```

---

### The names and tags did not follow the repository's convention

**Symptom:** `provider.tf` declared no `default_tags`. The two resources set `Name`, `Environment` and `Project` themselves, their names began with `tier1`, and the root volume had no tag at all by the code.

**Cause:** why the tags were written so is not on record.

**Fix:** `default_tags` with `Project`, `Tier` and `ManagedBy` was added to `provider.tf` and the variable `project_name` to `variables.tf`; the `Environment` tag was removed (`docs/design-decisions.md`, decision 9). The deployment showed four tags on the instance and the group and three on the root volume (evidence section 2, block I5).

```bash
aws ec2 describe-tags --filters Name=resource-id,Values=<resource-id> --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```
