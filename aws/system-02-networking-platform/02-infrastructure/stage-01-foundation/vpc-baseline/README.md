# VPC Baseline

Provisions a VPC with public and private subnets across two availability zones, an internet gateway and a NAT gateway using Terraform as part of the **Networking Platform infrastructure foundation**.

The purpose of this project is to demonstrate how a network foundation can be provisioned using **Infrastructure as Code (IaC)**, and proven by a short-lived test fixture that traffic flows as the route tables say.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-02: Networking Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-level networking capability** for the Networking Platform.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_vpc` | VPC `10.0.0.0/16` with DNS support and DNS hostnames enabled (`us-east-1`) |
| `aws_subnet` | Two public subnets (`10.0.1.0/24`, `10.0.2.0/24`) and two private subnets (`10.0.10.0/24`, `10.0.11.0/24`) across `us-east-1a` and `us-east-1b` |
| `aws_internet_gateway` | Internet gateway attached to the VPC |
| `aws_eip` | Elastic IP for the NAT gateway |
| `aws_nat_gateway` | NAT gateway in the first public subnet, shared by both private subnets |
| `aws_route_table` | Public route table to the internet gateway, private route table to the NAT gateway |
| `aws_route_table_association` | Associates each subnet with the route table of its tier |

With `enable_test_fixture=true`, `fixture.tf` adds one security group and three `t3.micro` instances that exist only to prove the routing, and are destroyed with the rest.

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
vpc-baseline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions
├── main.tf              # VPC, subnets, gateways, route tables and associations
├── fixture.tf           # Test fixture, off by default
├── outputs.tf           # Output values (VPC, subnet and gateway IDs)
├── .terraform.lock.hcl  # Provider versions and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | AWS region for resource deployment |
| `project_name` | `string` | `tier2-vpc-baseline` | Prefix of every `Name` tag and value of the `Project` tag |
| `vpc_cidr` | `string` | `10.0.0.0/16` | IPv4 range of the VPC |
| `public_subnet_cidrs` | `list(string)` | `["10.0.1.0/24", "10.0.2.0/24"]` | One public subnet per entry, in the zone at the same position |
| `private_subnet_cidrs` | `list(string)` | `["10.0.10.0/24", "10.0.11.0/24"]` | One private subnet per entry, in the zone at the same position |
| `availability_zones` | `list(string)` | `["us-east-1a", "us-east-1b"]` | Zones for the subnets. Change them with the region |
| `enable_test_fixture` | `bool` | `false` | Creates the test fixture of `fixture.tf` |

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -var="enable_test_fixture=true" -out=vpc-baseline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply vpc-baseline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy -var="enable_test_fixture=true"
```

> The NAT gateway and its Elastic IP are charged for every hour they exist, and each started hour of the NAT gateway counts as a full hour. Destroy in the same sitting, then confirm the cleanup as step 10 of `docs/setup-guide.md` does. Leave out `-var="enable_test_fixture=true"` to work with the network alone.

---

## Outputs

After a successful `terraform apply`, the following values are returned:

| Output | Description |
|---|---|
| `vpc_id` | The ID of the VPC |
| `public_subnet_ids` | The IDs of the public subnets, in input order |
| `private_subnet_ids` | The IDs of the private subnets, in input order |
| `nat_gateway_id` | The ID of the NAT gateway |
| `internet_gateway_id` | The ID of the internet gateway |

Output of deployment-01, placed by script from the evidence file:

<!-- evidence: vpc-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output
internet_gateway_id = "igw-01fbc9cf72228e9f4"
nat_gateway_id = "nat-0a630a79fa2bca8a4"
private_subnet_ids = [
  "subnet-030c8e4e43fdad045",
  "subnet-0f3e9dfe0183c9d4f",
]
public_subnet_ids = [
  "subnet-07a81594983bdb2f3",
  "subnet-052595dd2b72bf785",
]
vpc_id = "vpc-07f37831242a97c23"
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, recorded in `docs/evidence/vpc-baseline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 18 added | Done | Section 1, block APPLY |
| I1 to I4: route tables, associations, NAT gateway and outputs as declared | PASS | Section 2, blocks I1 to I4 |
| B1: each private instance seen from the NAT gateway's address | PASS | Section 3, block B1 |
| B2: private instances have no public address and no route to the internet gateway (inspection) | PASS | Section 3, block B2 |
| B3: the public instance seen from its own public address | PASS | Section 3, block B3 |
| Destroy: the same 18 destroyed | Done | Section 4, block DESTROY |
| Cleanup: fourteen account checks all at 0 | PASS | Section 4, block CLEANUP |

---

## Troubleshooting

**Saved plan out of date before the apply**

A `terraform destroy` run by mistake after the plan was saved rewrote the state, so the plan was older than its state. Resolved by planning again and comparing the 18 resource addresses with the first plan.

**`VPCIdNotSpecified` on a dry run of `run-instances`**

A dry run meant to test a permission was answered on the missing network, because the region had no VPC yet. Resolved with a read-only IAM policy simulation.

---

## Learning Outcomes

- VPC network design with public and private subnets across availability zones
- Routing to an internet gateway and a NAT gateway, and what makes a subnet public
- Proving network behavior with a short-lived test fixture, without opening inbound access
- Applying a saved plan so that what was reviewed is what is created
- Terraform lifecycle management (`init`, `plan`, `apply`, `destroy`)
- Verifying a cleanup resource by resource via the AWS CLI
