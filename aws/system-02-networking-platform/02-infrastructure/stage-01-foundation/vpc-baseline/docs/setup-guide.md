# Setup Guide: VPC Baseline

Step-by-step instructions to deploy, verify, and tear down the VPC Baseline using Terraform.

This module provisions a VPC with two public and two private subnets across two availability zones, an internet gateway, and a NAT gateway with its Elastic IP. A test fixture, off by default, proves that traffic flows as the route tables say. It demonstrates how a network foundation is managed as Infrastructure as Code as part of the Networking Platform foundation.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/vpc-baseline-deployment-01.txt` and followed by its source. Resource IDs will differ in your account. Public addresses are masked: `<PUBLIC_IP_A>` is the NAT gateway's, `<PUBLIC_IP_B>` the public instance's. The deployment's scripts added `-input=false` and `-no-color` to the apply and the destroy, and `-auto-approve` to the destroy after a typed confirmation.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| Permissions | Create, describe, tag and delete in Amazon EC2: VPCs, subnets, internet gateways, Elastic IP addresses, NAT gateways, route tables and associations. For the fixture also images, security groups, instances and console output |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-02-networking-platform/02-infrastructure/stage-01-foundation/vpc-baseline
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active before proceeding:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
```

> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat.

---

## 3. Initialize Terraform

Downloads the AWS provider at the version the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: vpc-baseline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 1, block VERSIONS.*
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

Saves the plan to a file, so that what you review is exactly what is applied. The variable switches the test fixture on:

```bash
terraform plan -var="enable_test_fixture=true" -out=vpc-baseline-deployment-01.tfplan
terraform show -no-color vpc-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **18 to add**: 14 for the network and 4 for the fixture. Without the variable the plan holds the 14 of the network.

> A saved plan can hold sensitive values and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because the plan was already reviewed:

```bash
terraform apply vpc-baseline-deployment-01.tfplan
```

Expected output:

<!-- evidence: vpc-baseline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply vpc-baseline-deployment-01.tfplan
Apply complete! Resources: 18 added, 0 changed, 0 destroyed.
the apply script ran this command with -input=false and -no-color before the plan's name
resource addresses the saved plan held, 18, as the apply script showed them before the typed yes:
  aws_eip.nat
  aws_instance.fixture_private[0]
  aws_instance.fixture_private[1]
  aws_instance.fixture_public[0]
  aws_internet_gateway.main
  aws_nat_gateway.main
  aws_route_table.private
  aws_route_table.public
  aws_route_table_association.private[0]
  aws_route_table_association.private[1]
  aws_route_table_association.public[0]
  aws_route_table_association.public[1]
  aws_security_group.fixture[0]
  aws_subnet.private[0]
  aws_subnet.private[1]
  aws_subnet.public[0]
  aws_subnet.public[1]
  aws_vpc.main
source of the 18 lines: plat-s008-08c-apply-apply-r1.txt, the saved output of the apply script of this deployment
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> From this moment the NAT gateway and the fixture are charged. Go on to step 10 in the same sitting.

---

## 7. Verify the Network in AWS

### Via AWS CLI

The VPC and its tags:

```bash
aws ec2 describe-vpcs --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'Vpcs[].{Vpc:VpcId,Cidr:CidrBlock,State:State,Tags:Tags[].[Key,Value]}' --output json
```

<!-- evidence: vpc-baseline-deployment-01.txt section 2 block VPC -->
```text
$ aws ec2 describe-vpcs --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'Vpcs[].{Vpc:VpcId,Cidr:CidrBlock,State:State,Tags:Tags[].[Key,Value]}' --output json
[
    {
        "Vpc": "vpc-07f37831242a97c23",
        "Cidr": "10.0.0.0/16",
        "State": "available",
        "Tags": [
            [
                "ManagedBy",
                "terraform"
            ],
            [
                "Name",
                "tier2-vpc-baseline-vpc"
            ],
            [
                "Tier",
                "tier2"
            ],
            [
                "Project",
                "tier2-vpc-baseline"
            ]
        ]
    }
]
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 2, block VPC.*
<!-- /evidence -->

The four subnets, sorted by range as text:

```bash
aws ec2 describe-subnets --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'sort_by(Subnets,&CidrBlock)[].[SubnetId,CidrBlock,AvailabilityZone,State,MapPublicIpOnLaunch]' --output text
```

<!-- evidence: vpc-baseline-deployment-01.txt section 2 block SUBNETS -->
```text
$ aws ec2 describe-subnets --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'sort_by(Subnets,&CidrBlock)[].[SubnetId,CidrBlock,AvailabilityZone,State,MapPublicIpOnLaunch]' --output text
subnet-07a81594983bdb2f3	10.0.1.0/24	us-east-1a	available	True
subnet-030c8e4e43fdad045	10.0.10.0/24	us-east-1a	available	False
subnet-0f3e9dfe0183c9d4f	10.0.11.0/24	us-east-1b	available	False
subnet-052595dd2b72bf785	10.0.2.0/24	us-east-1b	available	True
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 2, block SUBNETS.*
<!-- /evidence -->

The public route table, its default route and its subnets:

```bash
aws ec2 describe-route-tables --filters Name=tag:Name,Values=tier2-vpc-baseline-public-rt --query 'RouteTables[].{RouteTable:RouteTableId,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId,State],Subnets:Associations[].SubnetId}' --output json
```

<!-- evidence: vpc-baseline-deployment-01.txt section 2 block I1 -->
```text
$ aws ec2 describe-route-tables --filters Name=tag:Name,Values=tier2-vpc-baseline-public-rt --query 'RouteTables[].{RouteTable:RouteTableId,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId,State],Subnets:Associations[].SubnetId}' --output json
[
    {
        "RouteTable": "rtb-0b02485d11e8699ab",
        "Routes": [
            [
                "10.0.0.0/16",
                "local",
                null,
                "active"
            ],
            [
                "0.0.0.0/0",
                "igw-01fbc9cf72228e9f4",
                null,
                "active"
            ]
        ],
        "Subnets": [
            "subnet-052595dd2b72bf785",
            "subnet-07a81594983bdb2f3"
        ]
    }
]
result: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The private route table, in the same form:

```bash
aws ec2 describe-route-tables --filters Name=tag:Name,Values=tier2-vpc-baseline-private-rt --query 'RouteTables[].{RouteTable:RouteTableId,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId,State],Subnets:Associations[].SubnetId}' --output json
```

<!-- evidence: vpc-baseline-deployment-01.txt section 2 block I2 -->
```text
$ aws ec2 describe-route-tables --filters Name=tag:Name,Values=tier2-vpc-baseline-private-rt --query 'RouteTables[].{RouteTable:RouteTableId,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId,State],Subnets:Associations[].SubnetId}' --output json
[
    {
        "RouteTable": "rtb-0f0e7eafcbf415f71",
        "Routes": [
            [
                "10.0.0.0/16",
                "local",
                null,
                "active"
            ],
            [
                "0.0.0.0/0",
                null,
                "nat-0a630a79fa2bca8a4",
                "active"
            ]
        ],
        "Subnets": [
            "subnet-0f3e9dfe0183c9d4f",
            "subnet-030c8e4e43fdad045"
        ]
    }
]
result: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The NAT gateway, its state, subnet and address:

```bash
aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=tier2-vpc-baseline --query 'NatGateways[].[NatGatewayId,State,SubnetId,NatGatewayAddresses[0].AllocationId,NatGatewayAddresses[0].PublicIp]' --output text
```

<!-- evidence: vpc-baseline-deployment-01.txt section 2 block I3 -->
```text
$ aws ec2 describe-nat-gateways --filter Name=tag:Project,Values=tier2-vpc-baseline --query 'NatGateways[].[NatGatewayId,State,SubnetId,NatGatewayAddresses[0].AllocationId,NatGatewayAddresses[0].PublicIp]' --output text
nat-0a630a79fa2bca8a4	available	subnet-07a81594983bdb2f3	eipalloc-059a7883c15ff61ca	<PUBLIC_IP_A>
result: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

### Via AWS Console

1. Open the VPC console in `us-east-1` and choose **Your VPCs**.
2. Select `tier2-vpc-baseline-vpc` and open the **Resource map** tab.
3. Confirm the four subnets, the two route tables, the internet gateway and the NAT gateway, and the connections between them.

### Via Terraform Output

```bash
terraform output
```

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

Each output beside the ID the inspection returned. This block is the capture script's comparison, not one command's output; its last row compares the public default route with the internet gateway:

<!-- evidence: vpc-baseline-deployment-01.txt section 2 block I4 -->
```text
output | value from terraform output | ID inspected | inspected as | match
vpc_id | vpc-07f37831242a97c23 | vpc-07f37831242a97c23 | the VPC carrying the project tag | yes
public_subnet_ids | subnet-07a81594983bdb2f3 subnet-052595dd2b72bf785 | subnet-07a81594983bdb2f3 subnet-052595dd2b72bf785 | the subnets of the public route table | yes
private_subnet_ids | subnet-030c8e4e43fdad045 subnet-0f3e9dfe0183c9d4f | subnet-030c8e4e43fdad045 subnet-0f3e9dfe0183c9d4f | the subnets of the private route table | yes
nat_gateway_id | nat-0a630a79fa2bca8a4 | nat-0a630a79fa2bca8a4 | the NAT gateway inspected in I3 | yes
internet_gateway_id | igw-01fbc9cf72228e9f4 | igw-01fbc9cf72228e9f4 | the internet gateway carrying the project tag | yes
default route of the public route table -> igw-01fbc9cf72228e9f4 | internet gateway igw-01fbc9cf72228e9f4 | yes
result: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

---

## 8. Prove the Behavior

The fixture is three `t3.micro` instances: one in each private subnet and one in the first public subnet. Each asks a public service which address it is seen from and writes one line to its console. Nothing is opened inbound and no login is used.

List the instances, then read each console and look for the line beginning `PLAT-FIXTURE-CHECK`; repeat the read for some minutes if it is not there yet:

```bash
aws ec2 describe-instances --filters Name=tag:Role,Values=test-fixture Name=instance-state-name,Values=pending,running --query 'Reservations[].Instances[].{Name:Tags[?Key==`Name`]|[0].Value,Id:InstanceId,Subnet:SubnetId,Private:PrivateIpAddress,Public:PublicIpAddress,State:State.Name}' --output json
aws ec2 get-console-output --instance-id <instance-id> --latest --query Output --output text
```

The three blocks below are the capture script's record of each check. B1: each private instance is seen from the NAT gateway's address. B2: each private instance has no public address and no route to the internet gateway; an inspection, nothing probed from outside. B3: the public instance is seen from its own address.

<!-- evidence: vpc-baseline-deployment-01.txt section 3 block B1 -->
```text
instance tier2-vpc-baseline-fixture-private-1 i-0801393947ebb8656
  subnet: subnet-030c8e4e43fdad045 (private subnet 1)
  private address: 10.0.10.80
  public address: none
  address it is seen from: <PUBLIC_IP_A> (after 1 attempts)
  NAT gateway's public address: <PUBLIC_IP_A>
  result: PASS
instance tier2-vpc-baseline-fixture-private-2 i-069d223e1193d07bb
  subnet: subnet-0f3e9dfe0183c9d4f (private subnet 2)
  private address: 10.0.11.182
  public address: none
  address it is seen from: <PUBLIC_IP_A> (after 1 attempts)
  NAT gateway's public address: <PUBLIC_IP_A>
  result: PASS
result of B1: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

<!-- evidence: vpc-baseline-deployment-01.txt section 3 block B2 -->
```text
instance tier2-vpc-baseline-fixture-private-1 i-0801393947ebb8656
  public address: none
  route table of its subnet subnet-030c8e4e43fdad045: rtb-0f0e7eafcbf415f71
    route 10.0.0.0/16 -> local (active)
    route 0.0.0.0/0 -> nat-0a630a79fa2bca8a4 (active)
  route to an internet gateway in that table: none
  result: PASS (inspection; nothing probed the instance from outside)
instance tier2-vpc-baseline-fixture-private-2 i-069d223e1193d07bb
  public address: none
  route table of its subnet subnet-0f3e9dfe0183c9d4f: rtb-0f0e7eafcbf415f71
    route 10.0.0.0/16 -> local (active)
    route 0.0.0.0/0 -> nat-0a630a79fa2bca8a4 (active)
  route to an internet gateway in that table: none
  result: PASS (inspection; nothing probed the instance from outside)
result of B2: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

<!-- evidence: vpc-baseline-deployment-01.txt section 3 block B3 -->
```text
instance tier2-vpc-baseline-fixture-public-1 i-09be6e4fb75ef187a
  subnet: subnet-07a81594983bdb2f3 (public subnet 1)
  private address: 10.0.1.49
  public address: <PUBLIC_IP_B>
  address it is seen from: <PUBLIC_IP_B> (after 1 attempts)
  NAT gateway's public address: <PUBLIC_IP_A>
  result: PASS
result of B3: PASS
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

> A line with `seen_from=NONE` means no answer in thirty attempts. For a private instance, check the NAT gateway and the private route table first.

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see 18 addresses. The list the state held in deployment-01, read just before the destroy, is in the output of step 10.

---

## 10. Destroy the Infrastructure

Removes everything the plan added, the fixture included. Give the variable again so that Terraform evaluates the configuration it applied:

```bash
terraform destroy -var="enable_test_fixture=true"
```

Expected output:

<!-- evidence: vpc-baseline-deployment-01.txt section 4 block DESTROY -->
```text
$ terraform destroy -var="enable_test_fixture=true"
Destroy complete! Resources: 18 destroyed.
read back: the state lists no resource
the destroy script ran this command with -input=false, -no-color and -auto-approve, after a typed yes given to the script
resource addresses the state listed before the destroy, 18, from terraform state list:
  aws_eip.nat
  aws_instance.fixture_private[0]
  aws_instance.fixture_private[1]
  aws_instance.fixture_public[0]
  aws_internet_gateway.main
  aws_nat_gateway.main
  aws_route_table.private
  aws_route_table.public
  aws_route_table_association.private[0]
  aws_route_table_association.private[1]
  aws_route_table_association.public[0]
  aws_route_table_association.public[1]
  aws_security_group.fixture[0]
  aws_subnet.private[0]
  aws_subnet.private[1]
  aws_subnet.public[0]
  aws_subnet.public[1]
  aws_vpc.main
source of the 18 lines: plat-s008-10b-destroy-apply-r1.txt, the saved output of the destroy script of this deployment
the two lists hold the same 18 addresses: yes
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left, resource by resource. Each command returns a count, and each must be 0. Replace `<vpc-id>` with the ID from `terraform output`:

```bash
aws ec2 describe-nat-gateways --query 'length(NatGateways[?State!=`deleted`])'
aws ec2 describe-addresses --query 'length(Addresses)'
aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=<vpc-id> --query 'length(NetworkInterfaces)'
aws ec2 describe-instances --filters Name=tag:Role,Values=test-fixture Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down --query 'length(Reservations[].Instances[])'
aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down --query 'length(Reservations[].Instances[])'
aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-vpc-baseline-fixture --query 'length(SecurityGroups)'
aws ec2 describe-volumes --filters Name=status,Values=available --query 'length(Volumes)'
aws ec2 describe-volumes --query 'length(Volumes)'
aws ec2 describe-subnets --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'length(Subnets)'
aws ec2 describe-route-tables --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'length(RouteTables)'
aws ec2 describe-internet-gateways --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'length(InternetGateways)'
aws ec2 describe-vpcs --filters Name=tag:Project,Values=tier2-vpc-baseline --query 'length(Vpcs)'
aws ec2 describe-vpcs --filters Name=cidr,Values=10.0.0.0/16 --query 'length(Vpcs)'
aws ec2 describe-vpcs --query 'length(Vpcs)'
```

<!-- evidence: vpc-baseline-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check in us-east-1 after the destroy, with the count it returned
NAT gateways not in the state deleted: 0
Elastic IPs in the region: 0
network interfaces in the project's VPC vpc-07f37831242a97c23: 0
fixture instances not terminated: 0
instances not terminated, any kind: 0
the fixture's security group: 0
volumes not attached to anything: 0
volumes in the region, any state: 0
subnets carrying the project's tag: 0
route tables carrying the project's tag: 0
internet gateways carrying the project's tag: 0
VPCs carrying the project's tag: 0
VPCs with the project's range 10.0.0.0/16: 0
VPCs in the region, any: 0
the local state lists no resource: yes
checks that were not 0 at the first read and were repeated until they were: none
result of the cleanup: PASS, nothing of this deployment is left
```
*Source: `docs/evidence/vpc-baseline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> Four of these counts cover the whole region: instances, volumes, Elastic IPs and VPCs. In an account with other work, read them as "no more than before".

**Cost control:** the NAT gateway and its Elastic IP are charged for every hour they exist. Deployment-01 existed for about 20 minutes, between the confirmation of the apply and the end of the destroy:

| Item | Rate in `us-east-1` | For about 20 minutes |
|---|---|---|
| NAT gateway | 0.045 USD per hour; each started hour is billed in full | 0.045 USD |
| Two public IPv4 addresses | 0.005 USD per hour each, billed by the second | about 0.003 USD |
| Three `t3.micro` instances | 0.0104 USD per hour each | about 0.010 USD |
| Three 8 GB gp3 root volumes | 0.08 USD per GB-month | about 0.001 USD |
| Data through the NAT gateway | 0.045 USD per GB | a fraction of a cent |

About 0.06 USD in all, a calculation from these rates and the recorded times, not a bill; 0.0888 USD for each hour left running. The rates were read from the AWS Price List service. Several price entries matched one resource and were chosen by their descriptions: the entry "per NAT Gateway Hour" for the zonal NAT gateway this module creates, and gp3 provisioned storage without the multi-zone configuration. Check current rates on [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/), [Amazon EC2 On-Demand pricing](https://aws.amazon.com/ec2/pricing/on-demand/) and [Amazon EBS pricing](https://aws.amazon.com/ebs/pricing/).

---

## Optional: Other Ranges, Zones or Region

All variables can be overridden with the `-var` flag:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var='availability_zones=["us-west-2a","us-west-2b"]' \
  -var="vpc_cidr=10.20.0.0/16" \
  -var='public_subnet_cidrs=["10.20.1.0/24","10.20.2.0/24"]' \
  -var='private_subnet_cidrs=["10.20.10.0/24","10.20.11.0/24"]'
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
aws_region           = "us-west-2"
availability_zones   = ["us-west-2a", "us-west-2b"]
vpc_cidr             = "10.20.0.0/16"
public_subnet_cidrs  = ["10.20.1.0/24", "10.20.2.0/24"]
private_subnet_cidrs = ["10.20.10.0/24", "10.20.11.0/24"]
```

Give each subnet list no more entries than `availability_zones`. The checks of steps 7 to 10 use the default name and range; change their filters if you change `project_name` or `vpc_cidr`.
