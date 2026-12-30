# EC2 Terraform Instance

Provisions one Amazon EC2 instance and its security group in the default VPC, using Terraform as part of the **Application Platform infrastructure foundation**.

The purpose of this project is to demonstrate how a small, closed compute baseline can be provisioned using **Infrastructure as Code (IaC)**, and proven by inspection, by a line the instance writes at its first boot, and by a connection attempt that gets no answer.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-01: Application Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level compute capability** for the Application Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_security_group` | Security group with no inbound rule and one outbound rule, all traffic to `0.0.0.0/0` |
| `aws_instance` | One instance of the type `var.instance_type`, with an encrypted gp3 root volume, a metadata service that asks for a token, and a startup script |

The code reads two things it does not create: the default VPC of the Region and the newest Amazon Linux 2023 image. It declares no key pair, no instance profile and no subnet, and says why (`docs/design-decisions.md`, decisions 1 and 2).

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| A default VPC | One, in the Region you deploy to. Step 2 of `docs/setup-guide.md` shows how to see it and how to make one | [Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html) |

---

## Project Structure

```
ec2-terraform-instance/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # Two data sources, the security group and the instance
├── outputs.tf           # Output values (instance ID, public address)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region the provider is configured with, and the Region whose endpoint the startup script asks |
| `project_name` | `string` | `tier2-ec2-terraform-instance` | Value of the `Project` tag on every taggable resource, and the base of the resource names |
| `instance_type` | `string` | `t3.micro` | Instance type to launch. It must be an x86_64 type, as the image is |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -out=ec2-terraform-instance-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply ec2-terraform-instance-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy
```

> The instance, its root volume and its public IPv4 address cost money from the apply until the destroy. Destroy in the same sitting and confirm the cleanup as step 10 of `docs/setup-guide.md` does; the rates are there. The default VPC is not part of this project's state and stays.

---

## Outputs

After a successful `terraform apply`, the following values are returned:

| Output | Description |
|---|---|
| `instance_id` | The ID of the EC2 instance |
| `public_ip` | The public IPv4 address of the instance, assigned by its default subnet |

Output of deployment-01, placed by script from the evidence file. The public address is masked:

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
instance_id = "i-0d071b8ecbd161e2f"
public_ip = "<PUBLIC_IP_A>"
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, recorded in `docs/evidence/ec2-terraform-instance-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 2 added | Done | Section 1, block APPLY |
| I1: a running `t3.micro` in a default subnet of the default VPC, with one security group | PASS | Section 2, block I1 |
| I2: the image is Amazon Linux 2023 with kernel 6.18, owned by Amazon | PASS | Section 2, block I2 |
| I3: the security group has no inbound rule and one outbound rule | PASS | Section 2, block I3 |
| I4: the metadata service asks for a token; the root volume is gp3, encrypted and deleted with the instance | PASS | Section 2, block I4 |
| I5: four tags on the instance and the group, three on the root volume | PASS | Section 2, block I5 |
| I6: no key pair, no instance profile, one public address, CPU credits `unlimited` | PASS | Section 2, block I6 |
| B1: the instance runs, and its system and instance status checks passed | PASS | Section 3, block B1 |
| B2: the startup script ran, reached an HTTPS endpoint, and was refused by the metadata service without a token | PASS | Section 3, block B2 |
| B3: port 22 gives no answer, while the same machine reaches another host on port 22 | PASS | Section 3, block B3 |
| Destroy: the same 2 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the instance is terminated, and its volume, network interface and security group are absent | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**The plan finds no default VPC**

The Region has none, and the code does not make one. See section 3 of `docs/troubleshooting.md`.

**`Unsupported` or `InsufficientInstanceCapacity` at the launch**

The zone AWS picked does not offer the type, or has no room for it. See section 4 of `docs/troubleshooting.md`.

**A connection to the instance times out**

It is meant to: the security group has no inbound rule. See section 5 of `docs/troubleshooting.md`.

**The Region had no default VPC, although the documents said every account has one**

This happened in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- Launching an EC2 instance with Terraform from an image that is looked up and not typed in
- Security groups: what "no inbound rule" means, and how to prove it from outside
- Requiring a token of the instance metadata service, and testing the refusal
- Telling a setting the code declares from one the image, the subnet or the account supplies
- Proving that an instance works without logging in to it, and verifying a cleanup via the AWS CLI
