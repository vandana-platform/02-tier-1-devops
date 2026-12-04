# Troubleshooting: VPC Baseline

Common issues encountered when working with this Terraform module and their solutions.

Sections 1 to 8 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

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

### `UnauthorizedOperation`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)

**Symptom:**

```
UnauthorizedOperation
```

**Cause:** the identity running Terraform is not allowed one of the Amazon EC2 actions this module needs, such as creating a VPC, a NAT gateway or, with the fixture on, an instance.

**Fix:**
```bash
aws sts get-caller-identity --query Arn --output text
```
Attach a policy that allows the Amazon EC2 actions for VPCs, subnets, internet gateways, Elastic IP addresses, NAT gateways, route tables and their associations, and for the fixture also security groups and instances. If the message is encoded, decode it with `aws sts decode-authorization-message`.

---

### `AuthFailure`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)

**Symptom:**

```
AuthFailure
```

**Cause:** the credentials could not be validated, for example an expired session or the wrong profile.

**Fix:**
```bash
export AWS_PROFILE=<your-profile>
aws sts get-caller-identity --query Account --output text
```
Run the plan again only when this answers with the account you mean to deploy into.

---

## 3. VPC and Quota Errors

### `VpcLimitExceeded`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [Amazon VPC quotas](https://docs.aws.amazon.com/vpc/latest/userguide/amazon-vpc-limits.html)

**Symptom:**

```
VpcLimitExceeded
```

**Cause:** the account already has as many VPCs in the Region as its quota allows.

**Fix:**
```bash
aws ec2 describe-vpcs --query 'Vpcs[].[VpcId,CidrBlock,IsDefault]' --output text
```
Remove a VPC that is no longer needed, or request a higher quota.

---

### `AddressLimitExceeded`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [Troubleshoot NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html)

**Symptom:**

```
AddressLimitExceeded
```

**Cause:** the account has allocated as many Elastic IP addresses as it may. The public NAT gateway of this module needs one.

**Fix:**
```bash
aws ec2 describe-addresses --query 'Addresses[].[AllocationId,AssociationId]' --output text
```
Release an address that is not associated with anything, or request a higher quota:
```bash
aws ec2 release-address --allocation-id <allocation-id>
```

---

### `NatGatewayLimitExceeded`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [Troubleshoot NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html)

**Symptom:**

```
NatGatewayLimitExceeded
```

**Cause:** the account has reached its quota of NAT gateways.

**Fix:**
```bash
aws ec2 describe-nat-gateways --query 'NatGateways[?State!=`deleted`].[NatGatewayId,State,SubnetId]' --output text
```
Delete a NAT gateway that is no longer needed, or request a higher quota.

---

## 4. Subnets and Addressing Errors

### Precondition failed: more subnets than zones

**Source:** the `precondition` blocks on `aws_subnet.public` and `aws_subnet.private` in `main.tf`; [custom conditions](https://developer.hashicorp.com/terraform/language/v1.5.x/expressions/custom-conditions)

**Symptom:** the plan stops with the message the code declares. For three public ranges and two zones it reads:

```
The variable public_subnet_cidrs has 3 entries and availability_zones has 2. Each subnet needs a zone: give at least as many zones as public subnets.
```

**Cause:** subnet N is placed in zone N. A subnet list longer than `availability_zones` leaves a subnet without a zone.

**Fix:** give one zone for each subnet, or fewer subnets:
```bash
terraform plan \
  -var='availability_zones=["us-east-1a","us-east-1b","us-east-1c"]' \
  -var='public_subnet_cidrs=["10.0.1.0/24","10.0.2.0/24","10.0.3.0/24"]'
```

---

### `InvalidSubnet.Conflict`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [Subnet CIDR blocks](https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html)

**Symptom:**

```
InvalidSubnet.Conflict
```

**Cause:** two ranges in `public_subnet_cidrs` and `private_subnet_cidrs` overlap, or a range overlaps a subnet that already exists in the VPC.

**Fix:** give ranges that do not overlap, all inside `vpc_cidr`:
```hcl
vpc_cidr             = "10.20.0.0/16"
public_subnet_cidrs  = ["10.20.1.0/24", "10.20.2.0/24"]
private_subnet_cidrs = ["10.20.10.0/24", "10.20.11.0/24"]
```

---

### `InvalidSubnet.Range`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html), [Subnet CIDR blocks](https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html)

**Symptom:**

```
InvalidSubnet.Range
```

**Cause:** a subnet range is not valid for the VPC. A subnet must lie inside the VPC's range and be between a `/28` and a `/16`.

**Fix:** compare each subnet range with the VPC's range, and keep each between a `/28` and a `/16`:
```bash
aws ec2 describe-vpcs --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'Vpcs[].CidrBlock' --output text
```

---

## 5. NAT Gateway and Internet Access

### NAT gateway creation fails

**Source:** [Troubleshoot NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html), section "NAT gateway creation fails"

**Symptom:** the NAT gateway goes to the state `failed`. The page lists the errors shown, among them:

```
Subnet has insufficient free addresses to create this NAT gateway
Network vpc-xxxxxxxx has no internet gateway attached
Elastic IP address eipalloc-xxxxxxxx is already associated
```

**Cause:** as the message says. A failed NAT gateway stays visible for about an hour and is then deleted by AWS.

**Fix:**
1. Read the failure of the gateway:
   ```bash
   aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=tier2-vpc-baseline --query 'NatGateways[].[NatGatewayId,State,FailureCode,FailureMessage]' --output text
   ```
2. Correct what it names, then destroy and apply again. In this module the NAT gateway waits for the internet gateway through `depends_on`.

---

### Instances in a private subnet cannot reach the internet

**Source:** [Troubleshoot NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html), section "Instances cannot access the internet"

**Symptom:** a private fixture instance writes this line, as `fixture.tf` declares for an instance that got no answer in thirty attempts:

```
PLAT-FIXTURE-CHECK seen_from=NONE attempts=30
```

**Cause:** the page lists what to check: the NAT gateway is `Available`; its public subnet routes to an internet gateway; the private subnet routes to the NAT gateway; security groups allow the outbound traffic; network ACLs do not block it.

**Fix:**
1. The NAT gateway's state and subnet:
   ```bash
   aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=tier2-vpc-baseline --query 'NatGateways[].[NatGatewayId,State,SubnetId,NatGatewayAddresses[0].AllocationId,NatGatewayAddresses[0].PublicIp]' --output text
   ```
2. The private route table's default route and associations:
   ```bash
   aws ec2 describe-route-tables --filters Name=tag:Name,Values=tier2-vpc-baseline-private-rt --query 'RouteTables[].{RouteTable:RouteTableId,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId,State],Subnets:Associations[].SubnetId}' --output json
   ```
3. The fixture's outbound rule, which allows TCP 443 only:
   ```bash
   aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-vpc-baseline-fixture --query 'SecurityGroups[].IpPermissionsEgress[].[IpProtocol,FromPort,ToPort]' --output text
   ```

---

## 6. Test Fixture

### No fixture line in the console output

**Source:** [get-console-output](https://docs.aws.amazon.com/cli/latest/reference/ec2/get-console-output.html), [instance console output](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-console.html)

**Symptom:** the console text has no line that begins with `PLAT-FIXTURE-CHECK`. There is no error.

**Cause:** without `--latest` the call returns output buffered around a change of instance state, so a line written later can be missing. The start-up script may also still be running: it tries up to thirty times, ten seconds apart.

**Fix:** read with `--latest`, and repeat for some minutes before drawing a conclusion:
```bash
aws ec2 get-console-output --instance-id <instance-id> --latest --query Output --output text
```

---

## 7. Destroy and Cleanup

### `DependencyViolation`

**Source:** [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)

**Symptom:**

```
DependencyViolation
```

**Cause:** something this module did not create still uses the VPC, a subnet or the security group, for example a network interface or an instance launched there by hand.

**Fix:**
1. List what is still in the VPC:
   ```bash
   aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=<vpc-id> --query 'NetworkInterfaces[].[NetworkInterfaceId,Description,Status]' --output text
   ```
2. Remove it, then destroy again:
   ```bash
   terraform destroy -var="enable_test_fixture=true"
   ```

---

## 8. Terraform State Problems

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

**Cause:** a saved plan describes changes against the state it was made from. Any command that writes the state afterwards makes the plan out of date. The third issue below is this case, caught before an apply was tried.

**Fix:** plan again, review, and apply the new file:
```bash
terraform plan -var="enable_test_fixture=true" -out=vpc-baseline-deployment-01.tfplan
terraform show -no-color vpc-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
terraform apply vpc-baseline-deployment-01.tfplan
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/vpc-baseline-deployment-01.txt`, sections 1 to 4). The issues below happened around them and are taken from the private record of the build.

### A dry run of `run-instances` was refused by the AWS CLI

**Symptom:** a dry run meant to ask whether the caller may start an instance ended with exit code 252 from the AWS CLI. No request reached AWS.

**Cause:** the command used the options `--min-count` and `--max-count`, which `aws ec2 run-instances` does not have. The check had been tested against stand-ins for the AWS CLI and passed there: a stand-in tests the logic of a script, not the command line it builds.

**Fix:** the command was corrected to `--count 1`. Before the paid window opened, every AWS read of the evidence capture and the cleanup was run once against the empty Region, where a refused command costs nothing. During the window all of them worked at the first attempt.

```bash
aws ec2 run-instances --dry-run --image-id <image-id> --instance-type t3.micro --count 1
```

---

### `VPCIdNotSpecified` on the corrected dry run

**Symptom:**

```
VPCIdNotSpecified
```

**Cause:** the Region had no VPC yet, so AWS answered on the missing network before it answered on the permission. A dry run could not settle the question while the Region was empty.

**Fix:** the question was put to IAM, read-only, with a policy simulation over the Amazon EC2 actions the apply and the destroy need. All 29 were answered allowed. A simulation does not evaluate an organization's service control policies or conditions that depend on a real resource.

```bash
aws iam simulate-principal-policy --policy-source-arn <caller-arn> --action-names ec2:RunInstances ec2:CreateVpc ec2:CreateNatGateway --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output text
```

---

### The saved plan went out of date before the apply

**Symptom:** after the plan had been saved and reviewed, a `terraform destroy` was run in the folder by mistake, before any apply. Terraform reported 0 destroyed. Nothing existed, so nothing was removed and nothing was charged.

**Cause:** the destroy rewrote `terraform.tfstate` and left a `terraform.tfstate.backup` beside the code, so the saved plan was older than its state.

**Fix:** the backup file and the stale plan were moved out of the folder, and the plan was made and reviewed again. It held the same 18 resource addresses as the first, and it is the one that was applied.

```bash
terraform plan -var="enable_test_fixture=true" -out=vpc-baseline-deployment-01.tfplan
```

---

### Several price entries matched one resource

**Symptom:** the rates for the cost approval were read from the AWS Price List service. For the NAT gateway and for the root volumes the filters returned more than one entry, so no rate could be picked automatically.

**Cause:** the price list holds separate entries for a zonal NAT gateway and for regional NAT gateways, and for gp3 storage with and without a multi-zone configuration.

**Fix:** the entries were chosen by their descriptions: the entry "per NAT Gateway Hour" for the zonal NAT gateway this module creates, and gp3 provisioned storage without the multi-zone configuration for the root volumes. The rates are in step 10 of `docs/setup-guide.md`.

```bash
aws pricing get-products --region us-east-1 --service-code AmazonEC2 --filters 'Type=TERM_MATCH,Field=productFamily,Value=NAT Gateway' Type=TERM_MATCH,Field=regionCode,Value=us-east-1 --query 'length(PriceList)'
```

---

### The evidence file did not list the resource addresses

**Symptom:** on review, the evidence file said 18 added and 18 destroyed without naming the resources, and its lines beginning with `$` were shorter than the commands that had run.

**Cause:** the capture wrote only Terraform's summary lines, and showed the commands without the options the scripts added.

**Fix:** a script added the 18 addresses to the blocks APPLY and DESTROY from the saved outputs of the same deployment: the list the saved plan held, and the list `terraform state list` returned before the destroy. Both lists are the same 18. It wrote one line in each block on how the command was run, and the file's header says these lines were added after the first review. The stronger capture is to list the state directly after the apply and directly before the destroy, so that both lists come from the state.

```bash
terraform state list
```
