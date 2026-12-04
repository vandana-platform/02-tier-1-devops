# Design Decisions: VPC Baseline

This document records the key design decisions made during the implementation of the VPC Baseline module, along with the rationale and trade-offs considered. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. One NAT Gateway for Both Private Subnets

**Decision:** The code creates a single NAT gateway, in the first public subnet, and the one private route table sends the default route of both private subnets to it.

**Rationale:**
- A NAT gateway is charged for each hour it exists and for each gigabyte it processes ([Pricing for NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html), [Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/)). It is the main cost of this project, and one is the smallest number that gives the private subnets a way out.
- A baseline should show the pattern with the fewest moving parts: one gateway, one private route table.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One hourly charge, not one per zone | AWS documents that a zonal NAT gateway, the default and the kind this code creates, is created in one availability zone and is redundant only inside that zone ([NAT gateway basics](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html), [CreateNatGateway](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_CreateNatGateway.html)). If that zone fails, both private subnets lose their route to the internet |
| One private route table to read and reason about | Traffic from the private subnet in the second zone crosses zones to reach the gateway |

**Comparison: one NAT gateway against one per zone:**

| | One zonal NAT gateway (this code) | One zonal NAT gateway per zone | Source |
|---|---|---|---|
| NAT gateways | 1, in the first public subnet | 2, one in the public subnet of each zone | This code: `main.tf` lines 61 to 63. Per zone: [NAT gateway basics](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html) |
| NAT gateway hours charged | 1 for each hour | 2 for each hour | [Pricing for NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html): each hour a NAT gateway is available is charged |
| Private route tables | 1, its default route to the one gateway | 2, the default route of each zone to the gateway in that zone | This code: `main.tf` lines 82 to 86. Per zone: [NAT gateway basics](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html) |
| If the zone of a gateway is down | Both private subnets lose internet access | Only the private subnet in that zone; AWS gives this layout as the way to improve resiliency | [NAT gateway basics](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html) |
| Traffic that crosses zones to reach a gateway | From the private subnet in the second zone | None: each private subnet uses the gateway in its own zone | This code: `main.tf` lines 82 to 86 and 98 to 101. [Pricing for NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html) links such traffic to data transfer charges |

**When to change:** When workloads in the private subnets must keep outbound access through the loss of a zone.

**Production mitigations:**
1. One NAT gateway per zone, each in that zone's public subnet, with one private route table per zone that points to its own gateway.
2. VPC endpoints for the AWS services the workloads use most, so that this traffic does not pass through the NAT gateway. AWS names both measures as ways to reduce NAT gateway charges ([Pricing for NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html)).
3. A regional NAT gateway: one NAT gateway that works across the availability zones of the VPC, with redundancy and availability across them. The mode is chosen when the gateway is created, and the default is zonal ([CreateNatGateway](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_CreateNatGateway.html)).

---

## 2. Two Fixed Availability Zones

**Decision:** The zones are the variable `availability_zones`, with the fixed default `us-east-1a` and `us-east-1b`. The code does not look zones up.

**Rationale:**
- The code names what it builds. A reader sees the zones in `variables.tf` and in the plan, and they do not depend on the order in which AWS returns a list.
- A lookup would be a data source that runs at every plan. With fixed names the project as written makes no read call to plan.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The plan is the same on every run | The default works only in `us-east-1`. A reader who changes `aws_region` must change `availability_zones` in the same command |
| No data source, no extra permission | A zone name can stand for a different physical location in another account, which AWS describes with its zone IDs ([AZ IDs](https://docs.aws.amazon.com/global-infrastructure/latest/regions/az-ids.html)). For one VPC in one account that does not matter |

**When to change:** When the same code must run unchanged in several regions, or when subnets in different accounts must sit in the same physical zone. Then look the zones up, or pass zone IDs.

---

## 3. Subnets Matched to Zones by Position, with a Check

**Decision:** Subnet N of each list is placed in zone N of `availability_zones`. A precondition on each subnet resource stops the plan with a message when a subnet list is longer than the zone list.

**Rationale:**
- Three plain lists are the simplest input a reader can change.
- Without the check, a list that is too long ends in an index error that does not say which variable to fix. The precondition names both variables and both lengths.
- A precondition is used and not a validation on the variable, because the condition compares two variables. Terraform documents that it evaluates a precondition after `count` and before the resource's configuration arguments, so the precondition can take precedence over an error in an argument, and that preconditions are available from Terraform 1.2 ([custom conditions](https://developer.hashicorp.com/terraform/language/v1.5.x/expressions/custom-conditions)). That fits the version this project requires.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Simple inputs, a clear error | The link between a subnet and its zone is its position in a list, which is easy to break by reordering |
| Fewer zones than subnets is refused | More zones than subnets is accepted and the extra zones are unused |

**When to change:** When subnets need properties of their own beyond a range and a zone. Then use one map variable keyed by subnet name, with `for_each`.

---

## 4. One Route Table per Tier, Routes Declared Inline

**Decision:** There is one public route table and one private route table. Each declares its default route inside the route table resource.

**Rationale:**
- Both public subnets share the same route to the internet gateway, and with a single NAT gateway both private subnets share the same route as well.
- Inline routes keep the whole table in one block.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Two tables describe the whole network | A per-zone design (decision 1) needs one private table per zone |
| The table and its routes are read in one place | Adding a route later means editing the route table block itself |

**When to change:** With decision 1: one private route table per zone when there is one NAT gateway per zone.

---

## 5. Public Subnets Assign a Public Address at Launch

**Decision:** The public subnets set `map_public_ip_on_launch = true`. The private subnets do not set it.

**Rationale:**
- It is what makes a subnet behave as public for whatever is launched into it without further settings.
- The test fixture does not rely on it: its instances set their public address on or off themselves.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| An instance launched in a public subnet is reachable through the internet gateway, subject to its security group | Anything launched there gets a public IPv4 address unless it opts out, and AWS charges for public IPv4 addresses ([Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/)) |

**When to change:** When the public subnets should hold only load balancers and NAT gateways. Then set it to false and give a public address only to what needs one.

---

## 6. DNS Support and DNS Hostnames Enabled

**Decision:** The VPC sets `enable_dns_support` and `enable_dns_hostnames` to true.

**Rationale:**
- With DNS support on, name resolution inside the VPC needs no further setup. The test fixture depends on that: each instance reaches a service by its name.
- DNS hostnames is switched on for whatever is launched into this VPC later. Nothing in this project uses it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Name resolution works with no further setup | None for this project |

**When to change:** Only when name resolution is provided another way by design.

---

## 7. Tags Through the Provider's Default Tags

**Decision:** `Project`, `Tier` and `ManagedBy` are set once, in `default_tags` in `provider.tf`. Each resource sets only its own `Name`, and the subnets also set `Type`.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. A tag set on a resource overrides a default tag of the same name ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)).
- `Project` identifies everything this code created, which the cleanup checks use.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One place to change a common tag | A reader must look in `provider.tf` to see all the tags of a resource |
| Every taggable resource is found by one tag | Resources that cannot carry tags, such as route table associations, are not found by it |

**When to change:** When different resources need different owners or cost centers. Then add those tags per resource.

---

## 8. Local State, No Backend

**Decision:** The code declares no backend. State is the file `terraform.tfstate` in this folder and is never committed.

**Rationale:**
- One person applies and destroys this project in one sitting.
- A remote backend needs resources of its own, which would have to exist before this project and outlive it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No locking and no shared copy |
| No extra resources to pay for or clean up | State holds resource details in plain text on the machine. It must be kept out of git and backed up somewhere private |

**Production mitigations:**
1. A remote backend with locking and encryption at rest.
2. State access limited to the people and pipelines that run Terraform.

---

## 9. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file is committed and holds the exact provider version.

**Rationale:**
- The code uses a precondition, which needs Terraform 1.2 or later. `>= 1.5.0` is the floor this project sets, above that.
- The lock file makes every `terraform init` install the same provider build.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | Moving to a newer provider is a deliberate step: `terraform init -upgrade`, then a review of the plan |
| A clear floor for the Terraform version | The AWS provider is held to major version 5 |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.

---

## 10. A Test Fixture in the Code, Off by Default

**Decision:** `fixture.tf` declares three small instances and one security group that exist only when `enable_test_fixture` is true. The default is false.

**Rationale:**
- This project builds only a network. That a route exists does not show that traffic passes. Something has to send traffic, and the fixture is the smallest thing that does.
- Keeping it in the code means the saved plan and the destroy cover it, and anyone can repeat the check.
- The instances have no key pair, no IAM role and no inbound rule. Each reports the address it is seen from as one line on its console, which is read from outside with the EC2 API.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Behavior is proven, not inferred from routes | Three instances, three root volumes and one more public IPv4 address are charged while the fixture exists |
| Nothing is opened to the internet to run the check | The check shows outbound access. It does not probe a private instance from outside: that it cannot be reached is shown by inspection, from its missing public address and the routes of its subnet |
| Off by default, so the project as written is network only | One more file and one more variable to read |

**When to change:** Never switch it on in an environment that is meant to stay. It is for a deployment that is destroyed in the same sitting.

---

## 11. What This Baseline Leaves Out

**Decision:** The code declares no network ACL of its own, no VPC flow logs, no VPC endpoints and no IPv6 range.

**Rationale:**
- Each is a subject of its own, and each would add resources, cost or permissions that the outcome of this project, a VPC with working public and private subnets, does not need.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A small project that can be read in one sitting | The subnets use the VPC's default network ACL. No traffic is logged. Traffic to AWS services leaves through the NAT gateway |

**Recommended next step:** Before real workloads use this network, add flow logs, gateway endpoints for the services in use, and one NAT gateway per zone (decision 1).
