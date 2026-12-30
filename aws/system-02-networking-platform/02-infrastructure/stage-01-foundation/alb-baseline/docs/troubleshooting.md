# Troubleshooting: ALB Baseline

Sections 1 to 6 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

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

## 2. The Default VPC and Its Subnets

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

### One of the two zones has no default subnet

**Source:** [aws_subnet](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/subnet), [Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)

**Symptom:** the plan stops at `data.aws_subnet.default` for one zone. The pages give no fixed message, so none is shown.

**Cause:** the default subnet of that zone was deleted. The code takes the first two zones by name and does not look for another one.

**Fix:** see which zones have a default subnet, then make the missing one:
```bash
aws ec2 describe-subnets --filters Name=default-for-az,Values=true --query 'sort_by(Subnets,&AvailabilityZone)[].[AvailabilityZone,SubnetId]' --output text
aws ec2 create-default-subnet --availability-zone us-east-1a --query Subnet.SubnetId --output text
```

---

### `InvalidSubnet`

**Source:** [CreateLoadBalancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateLoadBalancer.html), [Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)

**Symptom:**

```
InvalidSubnet
```

**Cause:** a subnet has no free addresses. A load balancer needs at least eight in each subnet, so that it can scale.

**Fix:** read the free addresses, and remove what uses them up, or give the load balancer other subnets in `main.tf`:
```bash
aws ec2 describe-subnets --filters Name=default-for-az,Values=true --query 'Subnets[].[AvailabilityZone,SubnetId,AvailableIpAddressCount]' --output text
```

---

## 3. Creating the Load Balancer

### `DuplicateLoadBalancerName`

**Source:** [CreateLoadBalancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateLoadBalancer.html), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:**

```
DuplicateLoadBalancerName
```

**Cause:** the account already has a load balancer of that name in the Region, with other settings. It can come from a second copy of this project, or from an apply whose state was lost.

**Fix:**
1. Find it:
   ```bash
   aws elbv2 describe-load-balancers --names tier2-alb-baseline-alb --query 'LoadBalancers[].[LoadBalancerName,State.Code,VpcId]' --output text
   ```
2. If it belongs to this project, bring it into the state rather than creating it again:
   ```hcl
   import {
     to = aws_lb.main
     id = "<load-balancer-arn>"
   }
   ```
3. If it belongs to a second copy, plan with another name:
   ```bash
   terraform plan -var="project_name=<another-name>" -out=alb-baseline-deployment-01.tfplan
   ```

---

### The name is not accepted

**Source:** [Create an Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html), [aws_lb](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb)

**Symptom:** the plan or the apply refuses the name of the load balancer. The pages give the rule and no fixed message.

**Cause:** the name may have 32 characters at most, only letters, digits and hyphens, and no hyphen at either end. `main.tf` adds `-alb` to `project_name`, so 28 characters are left. The target group follows the same rule with `-tg`.

**Fix:** count, then choose a shorter `project_name`:
```bash
NAME=<your-project-name>
echo "${#NAME} characters, 28 are allowed"
```

---

### `TooManyLoadBalancers`

**Source:** [CreateLoadBalancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateLoadBalancer.html)

**Symptom:**

```
TooManyLoadBalancers
```

**Cause:** the account has reached the number of load balancers it may have.

**Fix:** see which exist. Delete what is not needed, or ask for a higher quota:
```bash
aws elbv2 describe-load-balancers --query 'LoadBalancers[].[LoadBalancerName,Type,State.Code]' --output text
```

---

### The load balancer does not become `active`

**Source:** [Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)

**Symptom:** the state stays `provisioning`, or reads `failed` or `active_impaired`. There is no error message in the state itself.

**Cause:** `provisioning` is the normal state while it is being set up. `failed` means that it could not be set up. `active_impaired` means that it routes traffic and lacks what it needs to scale, such as free addresses.

**Fix:** read the state with its reason, and the free addresses of its subnets:
```bash
aws elbv2 describe-load-balancers --names tier2-alb-baseline-alb --query 'LoadBalancers[0].State' --output json
aws ec2 describe-subnets --filters Name=default-for-az,Values=true --query 'Subnets[].[AvailabilityZone,AvailableIpAddressCount]' --output text
```
For `failed`, destroy and apply again.

---

## 4. Targets and Health Checks

### `Target.Timeout`

**Source:** [Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html), [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)

**Symptom:**

```
Target.Timeout
```

**Cause:** the target does not answer the health check in time. Most often a security group is in the way: the group of the target must let in the load balancer on the port of the health check, and the group of the load balancer must let it out. Here both are port 80 (`docs/design-decisions.md`, decisions 3 and 8).

**Fix:** read the reason, then both groups:
```bash
aws elbv2 describe-target-health --target-group-arn "$(terraform output -raw target_group_arn)" --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason,TargetHealth.Description]' --output text
aws ec2 describe-security-groups --filters Name=tag:Project,Values=tier2-alb-baseline --query 'SecurityGroups[].{Name:GroupName,In:IpPermissions[].[FromPort,ToPort],Out:IpPermissionsEgress[].[FromPort,ToPort]}' --output json
```

---

### `Target.FailedHealthChecks`

**Source:** [Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html), [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)

**Symptom:**

```
Target.FailedHealthChecks
```

**Cause:** the load balancer reaches the instance, and no service answers as it should. In the test fixture that would mean that the startup script did not finish or that the web server is not running.

**Fix:** read the console output of the instance for errors of the startup script. It can hold private addresses, so do not share it. Then replace the instance:
```bash
aws ec2 get-console-output --instance-id <instance-id> --latest --query Output --output text | tail -40
terraform apply -var enable_test_fixture=true -replace='aws_instance.fixture[0]'
```

---

### `Target.ResponseCodeMismatch`

**Source:** [Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html), [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)

**Symptom:**

```
Target.ResponseCodeMismatch
```

**Cause:** the target answers with another code than 200, the success code this target group expects by default. A redirect to a login page or a missing file at `/` does that.

**Fix:** let the application answer with 200 on the path of the health check, or change the path or the expected codes in `main.tf`:
```hcl
health_check {
  path    = "/health"
  matcher = "200"
}
```

---

### `Target.NotInUse`

**Source:** [Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)

**Symptom:**

```
Target.NotInUse
```

**Cause:** the target group is not used by a listener of the load balancer, or the target is in a zone the load balancer is not enabled for. The state is then `unused`. The first case can also hold for a moment while the listener is still being made.

**Fix:** compare the zones of the load balancer and of the targets:
```bash
aws elbv2 describe-load-balancers --names tier2-alb-baseline-alb --query 'LoadBalancers[0].AvailabilityZones[].ZoneName' --output text
aws ec2 describe-instances --filters Name=tag:Project,Values=tier2-alb-baseline --query 'Reservations[].Instances[].[InstanceId,Placement.AvailabilityZone]' --output text
```

---

## 5. Requests to the Load Balancer

### Status 503

**Source:** [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)

**Symptom:** the load balancer answers with the status code 503.

**Cause:** the target group has no registered target, or all of them are `unused`. That is the normal state of this project without the test fixture (`docs/design-decisions.md`, decision 8).

**Fix:** switch the fixture on, or register your own targets:
```bash
terraform plan -var enable_test_fixture=true -out=alb-baseline-deployment-01.tfplan
terraform apply alb-baseline-deployment-01.tfplan
```

---

### Status 502 or 504

**Source:** [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)

**Symptom:** the load balancer answers with the status code 502 or 504.

**Cause:** with 502 the target closed the connection or sent an answer the load balancer could not read. With 504 no connection to the target came about within 10 seconds, or the target did not answer before the idle timeout.

**Fix:** see whether the load balancer or the target made the error. The first metric counts codes of the load balancer itself, the second those of the targets:
```bash
SUFFIX=$(terraform output -raw alb_arn | sed 's#.*:loadbalancer/##')
for M in HTTPCode_ELB_5XX_Count HTTPCode_Target_5XX_Count; do
  aws cloudwatch get-metric-statistics --namespace AWS/ApplicationELB --metric-name "$M" --dimensions Name=LoadBalancer,Value="$SUFFIX" --start-time "$(date -u -d '1 hour ago' +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" --period 300 --statistics Sum --query 'Datapoints[].Sum' --output json
done
```

---

### Clients cannot connect

**Source:** [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)

**Symptom:** a request to the DNS name gets no answer at all. There is no message from AWS.

**Cause:** on port 443 this is how the module is built: there is no listener and no rule for it (`docs/design-decisions.md`, decision 2). On port 80 it means that a rule or a route is missing: the subnets must be public, and the group must let the client in.

**Fix:** use `http://` and not `https://`. If port 80 gives no answer either, read the inbound rule and the scheme:
```bash
aws ec2 describe-security-groups --group-ids "$(terraform output -raw alb_security_group_id)" --query 'SecurityGroups[0].IpPermissions[].[FromPort,IpRanges[].CidrIp]' --output json
aws elbv2 describe-load-balancers --names tier2-alb-baseline-alb --query 'LoadBalancers[0].Scheme' --output text
```

---

## 6. Destroy and State

### The load balancer cannot be deleted

**Source:** [Edit attributes for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/edit-load-balancer-attributes.html), [aws_lb](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb)

**Symptom:** the destroy stops at `aws_lb.main`. The pages say that the deletion is prevented and give no fixed message.

**Cause:** deletion protection is on. The code sets it to `false` (`docs/design-decisions.md`, decision 4), so somebody turned it on by hand or changed the code.

**Fix:** be sure that nobody needs the load balancer any more, then turn the protection off and destroy again:
```bash
aws elbv2 modify-load-balancer-attributes --load-balancer-arn "$(terraform output -raw alb_arn)" --attributes Key=deletion_protection.enabled,Value=false --query 'Attributes[?Key==`deletion_protection.enabled`].Value' --output text
terraform destroy -var enable_test_fixture=true
```

---

### `ResourceInUse` at the target group

**Source:** [DeleteTargetGroup](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_DeleteTargetGroup.html)

**Symptom:**

```
ResourceInUse
```

**Cause:** a target group can be deleted only when no action of a listener refers to it. Another listener, made by hand or by other code, still does.

**Fix:** find the load balancer that uses it, remove that listener, then destroy again:
```bash
aws elbv2 describe-target-groups --names tier2-alb-baseline-tg --query 'TargetGroups[0].LoadBalancerArns' --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/g'
terraform destroy -var enable_test_fixture=true
```

---

### A load balancer or an instance exists and the state does not list it

**Source:** [Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:** a plan wants to create something that already runs. There is no error message until the apply.

**Cause:** the state file was lost, or an apply was ended while AWS was making the resource. Terraform knows only what its state maps to the code. It costs money until it is removed.

**Fix:**
1. Find what carries the names and the tag of the project:
   ```bash
   aws elbv2 describe-load-balancers --names tier2-alb-baseline-alb --query 'LoadBalancers[].[LoadBalancerName,State.Code]' --output text
   aws ec2 describe-instances --filters Name=tag:Project,Values=tier2-alb-baseline Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text
   ```
2. Import it, then destroy it with the rest:
   ```hcl
   import {
     to = aws_instance.fixture[0]
     id = "<instance-id>"
   }
   ```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/alb-baseline-deployment-01.txt`, sections 1 to 4). The four issues below were found on review of the earlier code before the deployment. They are taken from the private record of the build. The console view of the running resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

### Nothing stood behind the load balancer

**Symptom:** the earlier code declared a target group and registered no target in it. Every request would have been answered by the load balancer itself with an error, so no check could have shown that it works.

**Cause:** why no target was declared is not on record.

**Fix:** a test fixture was added in `fixture.tf`, off by default, with one instance in each zone (`docs/design-decisions.md`, decision 8). In deployment-01 both targets were healthy (evidence section 2, block I3) and answered all requests (evidence section 3, block B2).

```bash
aws elbv2 describe-target-health --target-group-arn "$(terraform output -raw target_group_arn)" --query 'TargetHealthDescriptions[].TargetHealth.State' --output text
```

---

### Port 443 was open and no listener used it

**Symptom:** on review, the security group let in port 443 from every address, and its description named HTTPS. The code had one listener, on port 80.

**Cause:** why the rule was written so is not on record.

**Fix:** the rule was removed and the description corrected (`docs/design-decisions.md`, decision 2). In deployment-01 the group had no rule for port 443 (evidence section 2, block I4), and a connection to it got no answer (evidence section 3, block B3).

```bash
aws ec2 describe-security-groups --group-ids "$(terraform output -raw alb_security_group_id)" --query 'SecurityGroups[0].IpPermissions[].FromPort' --output text
```

---

### The VPC and the subnets had to be typed in

**Symptom:** the variables `vpc_id` and `public_subnet_ids` had no default. A plan asked for IDs, and nothing in the folder said which subnets would do.

**Cause:** the code took the network as given and did not say what it needs: two subnets in two zones, both public.

**Fix:** three data sources in `main.tf` read the default VPC, the first two zones and their default subnets, and the two variables were removed (`docs/design-decisions.md`, decision 1). In deployment-01 the load balancer was in both default subnets (evidence section 2, block I1).

```bash
terraform plan -var enable_test_fixture=true
```

---

### The rules and tags were wider and thinner than they should be

**Symptom:** the outbound rule allowed every protocol to every address. The listener had no tag at all, and `provider.tf` declared no `default_tags`, so the tags `Tier` and `ManagedBy` were missing everywhere.

**Cause:** why they were written so is not on record.

**Fix:** the outbound rule now ends at the VPC (`docs/design-decisions.md`, decision 3), and `default_tags` in `provider.tf` puts the common tags on everything, the listener with a `Name` of its own (`docs/design-decisions.md`, decision 9). The deployment showed the one rule (evidence section 2, block I4) and the tags of every taggable resource (evidence section 2, block I5).

```bash
aws elbv2 describe-tags --resource-arns <listener-arn> --query 'TagDescriptions[0].Tags' --output json
```
