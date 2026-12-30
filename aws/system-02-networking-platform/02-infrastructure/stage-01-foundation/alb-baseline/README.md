# ALB Baseline

Provisions an internet-facing Application Load Balancer with its security group, a target group and an HTTP listener in the default VPC, using Terraform as part of the **Networking Platform infrastructure foundation**.

The purpose of this project is to demonstrate how a small load balancing baseline can be provisioned using **Infrastructure as Code (IaC)**, and proven by inspection, by requests that two Availability Zones answer, and by a port that gives no answer.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-02: Networking Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level traffic entry capability** for the Networking Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_lb` | One Application Load Balancer, internet-facing, in the default subnets of two Availability Zones |
| `aws_security_group` | Security group of the load balancer: in, TCP port 80 from `0.0.0.0/0`; out, TCP port 80 to the range of the VPC |
| `aws_lb_target_group` | One target group for HTTP on port 80, targets by instance ID, with a health check on the path `/` |
| `aws_lb_listener` | One listener for HTTP on port 80 that forwards to the target group |

That is four resources, and the target group is empty. A test fixture in `fixture.tf` adds five more, only when `enable_test_fixture` is true: two small instances with a security group of their own, and their two registrations in the target group. It proves behavior and is not part of what this project provides (`docs/design-decisions.md`, decision 8).

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| A default VPC | One, in the Region you deploy to, with a default subnet in its first two zones. Step 2 of `docs/setup-guide.md` shows how to see it and how to make one | [Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html) |

---

## Project Structure

```
alb-baseline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # The VPC lookup, the security group, load balancer, target group and listener
├── fixture.tf           # Test fixture, off by default
├── outputs.tf           # Output values (ARNs, DNS name, security group ID)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region the provider is configured with. The default VPC and the two zones are looked up in it |
| `project_name` | `string` | `tier2-alb-baseline` | Value of the `Project` tag on every taggable resource, and the base of the resource names |
| `enable_test_fixture` | `bool` | `false` | Creates the test fixture behind the load balancer. Used only to prove behavior |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -var enable_test_fixture=true -out=alb-baseline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply alb-baseline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy -var enable_test_fixture=true
```

These commands include the test fixture, as deployment-01 did. Without the `-var` option only the four resources of the project are created, and a request is answered with an error, because nothing stands behind the load balancer.

> The load balancer, its public IPv4 addresses and the two test instances cost money from the apply until the destroy, and port 80 is open to the internet for that time. Destroy in the same sitting and confirm the cleanup as step 10 of `docs/setup-guide.md` does; the rates are there. The default VPC is not part of this project's state and stays.

---

## Outputs

After a successful `terraform apply`, the following values are returned:

| Output | Description |
|---|---|
| `alb_arn` | The ARN of the load balancer. It holds the AWS account number |
| `alb_dns_name` | The public DNS name of the load balancer |
| `target_group_arn` | The ARN of the target group. It holds the AWS account number |
| `alb_security_group_id` | The ID of the security group of the load balancer |

Output of deployment-01, placed by script from the evidence file. The account number is masked:

<!-- evidence: alb-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
alb_arn = "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda"
alb_dns_name = "tier2-alb-baseline-alb-511369086.us-east-1.elb.amazonaws.com"
alb_security_group_id = "sg-0bf0dbdaa1e779f77"
target_group_arn = "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da"
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, made with the test fixture on and recorded in `docs/evidence/alb-baseline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 9 added, 4 of the project and 5 of the test fixture | Done | Section 1, block APPLY |
| I1: the load balancer is active, internet-facing and in the default subnets of two zones, with its one security group | PASS | Section 2, block I1 |
| I2: exactly one listener, HTTP on port 80, which forwards to the target group | PASS | Section 2, block I2 |
| I3: the health check is the one in the code, and both targets are healthy | PASS | Section 2, block I3 |
| I4: port 80 in and port 80 to the VPC out, no rule for port 443; the fixture lets in the load balancer only | PASS | Section 2, block I4 |
| I5: the tags of the load balancer, target group, listener, security groups, instances and root volumes | PASS | Section 2, block I5 |
| I6: deletion protection and access logs off, invalid header fields dropped; the instances have no public address | PASS | Section 2, block I6 |
| B1: a request from the internet to port 80 is answered with status 200 by the test page | PASS | Section 3, block B1 |
| B2: 20 of 20 requests are answered, and instances of both zones answer | PASS | Section 3, block B2 |
| B3: port 443 gives no answer, while port 80 of the same addresses connects | PASS | Section 3, block B3 |
| Destroy: the same 9 destroyed | Done | Section 4, block DESTROY |
| Cleanup: load balancer, target group, security groups and volumes are absent, the instances are terminated | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**The load balancer answers with status 503**

The target group has no registered target, which is its state without the test fixture. See section 5 of `docs/troubleshooting.md`.

**A target stays unhealthy**

The health check gets no answer or the wrong one. See section 4 of `docs/troubleshooting.md`.

**Nothing stood behind the load balancer**

This was found in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- Building an Application Load Balancer with Terraform: load balancer, listener, target group and how they refer to each other
- Reading the default VPC and choosing two zones in code, with no ID typed in
- Security groups in a chain: the internet reaches the load balancer, and only the load balancer reaches the targets
- Telling a load balancer that exists from one that works, and proving the second with requests
- Naming what a foundation-stage project leaves out: HTTPS, access logs and deletion protection
