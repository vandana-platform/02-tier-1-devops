# Interview Questions: VPC Baseline

DevOps-level interview questions on VPC networking with public and private subnets, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/vpc-baseline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational VPC Concepts

**Q1. What is a VPC, and what does this project put in one?**

A VPC is a virtual network that belongs to your AWS account, with an IP range you choose, subnets, gateways and security groups ([Plan your VPC](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-getting-started.html)). This project declares one VPC with the range `10.0.0.0/16`, two public and two private subnets across two availability zones, an internet gateway, and one NAT gateway with an Elastic IP. With the default variables the ten resource blocks of `main.tf` create fourteen resources. A test fixture in `fixture.tf` adds four more when it is switched on, which is how the deployment came to 18 (evidence section 1, block APPLY).

**VPC Layout of This Project**

```mermaid
flowchart TD
    VPC["VPC 10.0.0.0/16"] --> IGW["Internet gateway"]
    VPC --> PUB1["Public subnet 10.0.1.0/24, us-east-1a"]
    VPC --> PUB2["Public subnet 10.0.2.0/24, us-east-1b"]
    VPC --> PRV1["Private subnet 10.0.10.0/24, us-east-1a"]
    VPC --> PRV2["Private subnet 10.0.11.0/24, us-east-1b"]
    PUB1 --> NAT["NAT gateway with Elastic IP"]
```

---

**Q2. How many addresses can you use in one of this project's `/24` subnets, and what limits a subnet's range?**

251, not 256. AWS reserves the first four addresses and the last address of every subnet's CIDR block ([CreateSubnet](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_CreateSubnet.html)). A subnet can be between a `/28` and a `/16`, it must lie inside the VPC's range, and the blocks of the subnets of one VPC cannot overlap ([Subnet CIDR blocks](https://docs.aws.amazon.com/vpc/latest/userguide/subnet-sizing.html)). In `variables.tf` the four defaults are `10.0.1.0/24` and `10.0.2.0/24` for the public tier and `10.0.10.0/24` and `10.0.11.0/24` for the private tier, all inside `10.0.0.0/16`. The deployed instances got addresses from those ranges, for example `10.0.10.80` and `10.0.11.182` in the private subnets (evidence section 3, block B1).

---

**Q3. What makes a subnet public or private?**

Not its name and not a single flag. A subnet is public when its route table has a route to an internet gateway ([Example routing options](https://docs.aws.amazon.com/vpc/latest/userguide/route-table-options.html)). For an instance to use that route it also needs a public IPv4 address, and its security group and network ACL must allow the traffic ([Configuration for internet access](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-igw-internet-access.html)). In this code the two tiers differ in exactly two things: which route table a subnet is associated with, and `map_public_ip_on_launch = true` on the public subnets.

| | Public subnets | Private subnets |
|---|---|---|
| Default route | To the internet gateway | To the NAT gateway |
| Public address at launch | Yes | No |
| Evidence | Section 2, block I1 | Section 2, block I2 |

---

**Q4. What is an availability zone, and why does this project use two?**

A zone is one or more discrete data centers inside a Region, and AWS's guidance is to create subnets in more than one zone so that an application survives the loss of one ([Security best practices for your VPC](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-best-practices.html)). A subnet lives in exactly one zone, so two zones means at least two subnets per tier. The defaults are `us-east-1a` and `us-east-1b`, and the deployment placed one public and one private subnet in each (evidence section 2, block SUBNETS). The subnets are spread over two zones; the single NAT gateway is not, which Q14 comes back to.

---

**Q5. What is the difference between an internet gateway and a NAT gateway?**

| | Internet gateway | NAT gateway |
|---|---|---|
| Attached to | The VPC | A subnet, here the first public subnet |
| Direction | Both ways, for resources with a public address | Outbound from private subnets, without allowing unsolicited inbound connections from the internet ([Plan your VPC](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-getting-started.html)) |
| Needs | A route in the subnet's route table | An Elastic IP, and its own subnet must route to an internet gateway |
| In this project | `aws_internet_gateway.main` | `aws_nat_gateway.main` with `aws_eip.nat` |

The deployment showed the difference in one comparison. The instance in the public subnet was seen from its own public address, while both private instances were seen from the NAT gateway's address (evidence section 3, blocks B3 and B1).

---

**Q6. What do the two DNS settings of a VPC do, and which does this project need?**

`enableDnsSupport` decides whether the Amazon DNS server resolves names for instances in the VPC. `enableDnsHostnames` decides whether instances get DNS hostnames, and it can only be enabled when DNS support is on ([DescribeVpcAttribute](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_DescribeVpcAttribute.html), [ModifyVpcAttribute](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_ModifyVpcAttribute.html)). `main.tf` sets both to true. Only DNS support is used by this project: the test fixture reaches a service by its name. DNS hostnames is on for what is launched later; AWS requires both, for example, for private DNS with interface endpoints ([Understanding Amazon DNS](https://docs.aws.amazon.com/vpc/latest/userguide/AmazonDNS-concepts.html)). `docs/design-decisions.md`, decision 6, records that split.

---

## Subnets and Routing

**Q7. What does a route table hold, and what did this project's route tables look like once deployed?**

A route table is a list of routes, each a destination range and a target, and every subnet is associated with one. Both tables of this project held two routes. The first is the local route for `10.0.0.0/16`, which lets instances in the VPC reach each other by private address. The second is the default route, `0.0.0.0/0`: to the internet gateway in the public table and to the NAT gateway in the private one ([NAT gateway use cases](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-scenarios.html) shows the same pair). All four routes were in the state `active`, and each table listed its two subnets (evidence section 2, blocks I1 and I2). The code declares only the default routes; the local route comes with the VPC. There is one table per tier because every subnet of a tier needs the same route, and each route is written inside its table's block so that the table is read in one place. A gateway per zone would need a private table per zone (`docs/design-decisions.md`, decision 4).

---

**Q8. What does `map_public_ip_on_launch` do, and does the test fixture rely on it?**

It is the subnet attribute that decides whether a network interface created in the subnet gets a public IPv4 address, and an instance can still override it at launch ([Subnets for your VPC](https://docs.aws.amazon.com/vpc/latest/userguide/configure-subnets.html)). The public subnets set it to true and the private ones leave it unset; the deployment showed `True` for the two public subnets and `False` for the two private ones (evidence section 2, block SUBNETS). The fixture does not rely on it. Its instances set `associate_public_ip_address` themselves, true on the public one and false on the private ones, so the behavior check does not depend on a default (`fixture.tf`; `docs/design-decisions.md`, decision 5).

---

**Q9. How does the code decide which subnet goes into which zone, and what is the weakness?**

By position. `main.tf` uses `count = length(var.public_subnet_cidrs)`, and subnet N takes range N and zone N of `availability_zones`. Three plain lists are the simplest input a reader can change. The weakness is that the link between a subnet and its zone is only its place in a list: reordering a list changes which subnet is which, and Terraform would replace subnets to follow. The addresses show it, `aws_subnet.public[0]` and `aws_subnet.public[1]` (evidence section 1, block APPLY). When subnets need properties of their own I would move to one map keyed by subnet name with `for_each` (`docs/design-decisions.md`, decision 3).

---

**Q10. What happens if someone passes three subnet ranges and only two zones?**

Without a guard the plan fails with an index error that does not say which variable is wrong. This code has a `precondition` in the `lifecycle` block of each subnet resource that stops the plan with a message naming both variables and both lengths. A precondition is used and not a validation on the variable because the condition compares two variables ([custom conditions](https://developer.hashicorp.com/terraform/language/v1.5.x/expressions/custom-conditions)). More zones than subnets is accepted, and the extra zones go unused. The deployment did not exercise this failing case, so I describe it from `main.tf` and say so; the message is quoted in `docs/troubleshooting.md`, section 4.

---

**Q11. Why are the zone names fixed in a variable and not looked up with a data source?**

So that the code names what it builds. A reader sees `us-east-1a` and `us-east-1b` in `variables.tf` and in the plan, and the result does not depend on the order in which a list comes back. A lookup would also be a data source that runs at every plan; with fixed names the network makes no read call to plan. The cost is that the default works only in `us-east-1`: changing `aws_region` means changing `availability_zones` in the same command. A zone name can also stand for a different physical location in another account, which AWS solves with zone IDs ([AZ IDs](https://docs.aws.amazon.com/global-infrastructure/latest/regions/az-ids.html)). `docs/design-decisions.md`, decision 2.

---

## NAT Gateway and Internet Access

**Q12. Walk through how an instance in a private subnet reaches the internet in this VPC.**

The instance sends the packet to its subnet's route table. The private table's default route points to the NAT gateway, which sits in the first public subnet. That subnet's table has a default route to the internet gateway. The NAT gateway replaces the instance's private source address with its own Elastic IP, so the internet sees the gateway's address and not the instance's ([NAT gateway use cases](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-scenarios.html)).

**Outbound Path From a Private Subnet**

```mermaid
flowchart LR
    A["Instance in a private subnet"] --> B["Private route table: 0.0.0.0/0 to NAT gateway"]
    B --> C["NAT gateway in public subnet 1"]
    C --> D["Public route table: 0.0.0.0/0 to internet gateway"]
    D --> E["Internet gateway"]
    E --> F["Internet sees the Elastic IP of the NAT gateway"]
```

---

**Q13. How did you prove that traffic takes that path, and not only that the routes exist?**

With a short-lived test fixture, because a network-only project has nothing that sends traffic. One small instance in each private subnet asked a public service which address it was seen from and wrote the answer as one line on its console. Both were seen from the public address of the NAT gateway, the same address the NAT gateway inspection returned (evidence section 3, block B1, against section 2, block I3). The control is the instance in the public subnet: it was seen from its own public address, not the gateway's (block B3). The fixture is off by default and was destroyed with everything else (`docs/design-decisions.md`, decision 10).

---

**Q14. Why one NAT gateway and not one per availability zone? What breaks?**

Cost against resilience. A zonal NAT gateway, the default and the kind this code creates, is created in one zone and is redundant only inside that zone ([CreateNatGateway](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/API_CreateNatGateway.html)). If resources in several zones share one gateway and its zone is down, the resources in the other zones lose internet access; AWS recommends a gateway in each zone with routing that keeps each zone on its own ([NAT gateway basics](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html)). The gateway is also this project's main cost, so one per zone doubles it.

| | One NAT gateway (this project) | One per zone |
|---|---|---|
| Hourly charge | One gateway | One per zone |
| Loss of the gateway's zone | Both private subnets lose outbound access | Only that zone is affected |
| Private route tables | One, shared | One per zone |
| Traffic from the second zone | Crosses zones | Stays in its zone |

The deployment confirms the cross-zone path works while the zone is healthy: the private instance in `us-east-1b` was seen from the gateway in `us-east-1a` (evidence section 3, block B1). `docs/design-decisions.md`, decision 1.

---

**Q15. How did you show that the private subnets cannot be reached from the internet?**

By inspection, and I say that it is an inspection. Each private instance has no public address, and the route table of its subnet has no route to an internet gateway (evidence section 3, block B2). The fixture's security group also has no inbound rule (`fixture.tf`). Nothing probed the instances from outside, so I do not call it a tested inbound block. That wording was a decision made before the code was written: the outbound half of "private" is a behavior check, the inbound half is stated as what it is.

---

**Q16. What is the Elastic IP for, and what did the evidence show about it?**

A public NAT gateway needs a public address that stays the same, and that is the Elastic IP: `aws_eip.nat` with `domain = "vpc"`, passed to the gateway as `allocation_id`. After the apply the gateway was in the state `available`, in the first public subnet, with an allocation ID and a public address (evidence section 2, block I3). That address is the one both private instances were seen from, which ties the Elastic IP to the outbound path. Two things follow in practice. A public NAT gateway cannot be created when the account has no Elastic IP left ([Work with NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-working-with.html)). And the address is charged while it exists, so it is on the cleanup list.

---

**Q17. A private instance cannot reach the internet. What do you check, in order?**

AWS's own list starts with the NAT gateway's state and the route tables ([Troubleshoot NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-troubleshooting.html)). My order for this VPC:

1. Is the NAT gateway `available`, and in a public subnet? (inspection I3)
2. Does the private route table have an active default route to it, and is the instance's subnet associated with that table? (inspection I2)
3. Does the gateway's own subnet route to the internet gateway? (inspection I1)
4. Does the instance's security group allow the outbound port? The fixture allows only TCP 443.
5. Is a network ACL in the way? This project declares none.

The fixture makes the failure visible without a login: an instance that gets no answer in thirty attempts writes `seen_from=NONE` (`fixture.tf`). In the deployment each instance got its answer at the first attempt.

---

**Q18. How is a NAT gateway charged, and how would you reduce what goes through it?**

Per hour that it exists and per gigabyte it processes, and each partial hour counts as a full hour ([Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/)). The rates read for this deployment were 0.045 USD per hour and 0.045 USD per gigabyte, so about 20 minutes of lab time cost a full hour of gateway. To reduce the data charge, AWS names two measures: keep resources and their gateway in the same zone, and use VPC endpoints for AWS services ([Pricing for NAT gateways](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html)). A gateway endpoint for Amazon S3 carries no additional charge and takes that traffic off the NAT gateway ([Gateway endpoints for Amazon S3](https://docs.aws.amazon.com/vpc/latest/privatelink/vpc-endpoints-s3.html)). This baseline declares no endpoint; `docs/design-decisions.md`, decision 11, lists it as left out.

---

## Terraform Patterns

**Q19. How is the configuration split across files, and why is the fixture in a file of its own?**

| File | Holds |
|---|---|
| `main.tf` | The ten resource blocks of the network |
| `variables.tf` | Seven typed variables, each with a description and a default |
| `outputs.tf` | Five outputs |
| `provider.tf` | The provider, its region and the default tags |
| `versions.tf` | The Terraform and provider constraints |
| `fixture.tf` | The test fixture: an image lookup, one security group, three instances |

Each file has one job, so a change to the provider constraint does not sit in the same diff as a resource. The fixture is separate because it is not part of what the project provides: a reader can see at a glance what the network is and what exists only to test it.

---

**Q20. How does the code switch the test fixture on and off, and why must the destroy be given the same variable?**

Each fixture block has a `count` that depends on the boolean `enable_test_fixture`: `count = var.enable_test_fixture ? 1 : 0` for the security group and the image lookup, and the number of private subnets or 0 for the private instances. A `count` of 0 means the resource does not exist ([count](https://developer.hashicorp.com/terraform/language/meta-arguments/count)). With the default, false, the plan holds 14 resources; with it true, 18. The destroy is given `-var="enable_test_fixture=true"` again so that Terraform evaluates the same configuration it applied. The deployment's destroy removed 18, the same 18 addresses the state listed before it (evidence section 4, block DESTROY).

---

**Q21. How does Terraform order the resources, and where does this code use `depends_on`?**

Terraform orders resources by the references between them. The NAT gateway refers to the Elastic IP and the subnet, so those come first without anything being said. Nothing in its arguments mentions the internet gateway, so `main.tf` adds `depends_on = [aws_internet_gateway.main]`: the meta-argument states a dependency the arguments do not show ([meta-arguments](https://developer.hashicorp.com/terraform/language/meta-arguments)). The fixture uses the same idea. The private instances depend on the NAT gateway and the route table associations, so that their start-up script does not run before there is a way out.

**Dependency Graph of the Network and the Fixture**

```mermaid
graph TD
    VPC["aws_vpc.main"] --> IGW["aws_internet_gateway.main"]
    VPC --> PUB["aws_subnet.public"]
    VPC --> PRV["aws_subnet.private"]
    EIP["aws_eip.nat"] --> NAT["aws_nat_gateway.main"]
    PUB --> NAT
    IGW -. depends_on .-> NAT
    IGW --> RTPUB["aws_route_table.public"]
    NAT --> RTPRV["aws_route_table.private"]
    RTPUB --> APUB["aws_route_table_association.public"]
    RTPRV --> APRV["aws_route_table_association.private"]
    NAT -. depends_on .-> FIX["aws_instance.fixture_private"]
    APRV -. depends_on .-> FIX
```

---

**Q22. Why apply a saved plan, and what went wrong with one in this build?**

`terraform plan -out` writes the plan to a file and `terraform apply <file>` applies exactly that without asking again, so what was reviewed is what is created ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)). Two things can go wrong. The file can hold sensitive values, so it is never committed; the repository ignores `*.tfplan`. And it goes out of date when the state changes after it was made. That happened here: a `terraform destroy` was run by mistake before the apply. It changed nothing in AWS but rewrote the state file, so the reviewed plan was older than its state. The plan was made again, its 18 addresses compared with the first, and the new file applied (`docs/troubleshooting.md`, Issues Faced During Implementation).

**Saved Plan Workflow of This Build**

```mermaid
flowchart LR
    A["terraform plan -out"] --> B["Review: 18 to add"]
    B --> C{"State written since the plan?"}
    C -->|No| D["terraform apply of the saved file"]
    C -->|Yes| E["Plan again and compare the addresses"]
    E --> B
```

---

**Q23. What do `versions.tf` and the lock file each do?**

`versions.tf` states what is acceptable: Terraform `>= 1.5.0` and the AWS provider `~> 5.0`, which holds the provider to major version 5 ([Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions)). The dependency lock file records what was actually selected, with checksums, so that the next `terraform init` makes the same selection; HashiCorp says to commit it ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). The setup guide runs `terraform init -lockfile=readonly`, which does not change the lock file and verifies against the checksums recorded there ([terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)). The deployment ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS). `docs/design-decisions.md`, decision 9.

---

**Q24. How are tags applied, and what did the deployed VPC carry?**

Three tags are set once in `default_tags` in `provider.tf`: `Project`, `Tier` and `ManagedBy`. Each resource sets only `Name`, the subnets add `Type`, and the fixture adds `Role`. A tag set on a resource overrides a default tag of the same name ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)). The deployed VPC carried four: `ManagedBy`, `Name`, `Tier` and `Project` (evidence section 2, block VPC), which shows the provider's tags and the resource's own tag arriving together. The practical value showed at cleanup, where six of the fourteen checks find resources by a tag or a name. The limit is that a route table association cannot carry tags (`docs/design-decisions.md`, decision 7).

---

**Q25. The fixture looks its machine image up with a data source. What is the risk, and how is it handled?**

`data "aws_ami" "fixture"` asks for the most recent Amazon Linux 2023 image for x86_64 owned by Amazon, so the image is whatever is newest on the day of the plan. Two deployments can therefore run different images. For a fixture that exists for minutes and only runs `curl`, that is acceptable, and it avoids a hardcoded image ID that is valid in one Region only. It is handled in two ways. The lookup runs only when the fixture is on, because it has the same `count` switch. And the evidence file records which image this deployment actually ran, `ami-000d209a4fc9822c4`, in its header, so the result can be traced to an exact image. For a long-lived instance I would pin the image.

---

**Q26. How do you know the five outputs are right?**

By comparing each with what AWS returned, not by trusting the output. `outputs.tf` declares the VPC ID, the public and private subnet IDs, the NAT gateway ID and the internet gateway ID. After the apply each was set beside the ID found by inspection: the VPC by its tag, the subnets from the associations of each route table, the NAT gateway from its own inspection, the internet gateway by its tag. All five matched (evidence section 1, block OUTPUTS, and section 2, block I4). The subnet outputs are lists in the order of the input lists, which matters to a caller that takes `private_subnet_ids[0]`.

---

## Security

**Q27. What is the difference between a security group and a network ACL, and which does this project use?**

A security group works at the level of the resource and is stateful: the response to an allowed request is allowed back regardless of the rules in the other direction ([security groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html)). A network ACL works at the level of the subnet and is stateless, so each direction needs its own rule ([network ACLs](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-network-acls.html)).

| | Security group | Network ACL |
|---|---|---|
| Applies to | A resource, such as an instance | A subnet |
| State | Stateful | Stateless |
| In this project | One, for the fixture | None declared; the default network ACL applies |

The default network ACL allows all traffic in and out ([Default network ACL](https://docs.aws.amazon.com/vpc/latest/userguide/default-network-acl.html)). That is a shortcut of this baseline, and `docs/design-decisions.md`, decision 11, says so.

---

**Q28. The fixture's security group has no inbound rule and one outbound rule. Why does the test still work?**

Because the security group is stateful. The instance opens an outbound HTTPS connection, the one outbound rule allows TCP 443, and the answer to that request is allowed back without any inbound rule ([security groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html)). The outbound rule is narrow on purpose: the check needs one port, so one port is open, and not all traffic. The rule is declared inside the security group resource, which is why the fixture is four resources and the plan total is 18; a separate rule resource would have made it 19.

**Stateful Traffic of the Fixture**

```mermaid
flowchart LR
    I["Fixture instance"] -->|"Outbound TCP 443, allowed by the one egress rule"| SG["Security group, no inbound rule"]
    SG --> S["Address check service"]
    S -->|"Answer to that request"| SG
    SG -->|"Allowed back: stateful"| I
```

---

**Q29. The fixture instances have no key pair, no IAM role and no inbound rule. How do you get a result out of them?**

Through the console output. Each instance writes one line to its console device, and the line is read from outside with the EC2 API, `aws ec2 get-console-output --latest` ([get-console-output](https://docs.aws.amazon.com/cli/latest/reference/ec2/get-console-output.html)). Nothing has to be opened and nothing logged into, so the test does not weaken what it tests. The latest output can be read at any time on Nitro-based instances, where the default read returns output buffered around a change of state ([instance console output](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-console.html)). The start-up script holds no secret, so nothing sensitive reaches the console. The instances also set `http_tokens = "required"`, which makes the metadata service accept only requests with a session token ([instance metadata options](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html)); the script does not use that service, but the fixture should not be the one place with a weaker default. In the deployment the line was there for all three instances at the first read.

---

**Q30. How did you check that the caller had the permissions before paying for anything?**

Not by trying the apply. The first idea was a dry run of starting an instance, and it failed twice for reasons that had nothing to do with permission: once on a command option the CLI does not have, and once because the Region had no VPC yet, so AWS answered on the missing network first. The question was then put to IAM with a read-only policy simulation over the Amazon EC2 actions the apply and the destroy need, and all 29 were answered allowed. I say what that does not cover: a simulation does not evaluate an organization's service control policies or conditions that depend on a real resource. The steps are in `docs/troubleshooting.md`, Issues Faced During Implementation.

---

**Q31. How do you keep sensitive values out of a public repository in a project like this?**

Three layers. Files: state, saved plans and variable files are ignored by git; Terraform's style guide says the state file can contain secrets and belongs in `.gitignore` ([Style Guide](https://developer.hashicorp.com/terraform/language/style)). Evidence: the account ID and public addresses are replaced by stable placeholders, `<PUBLIC_IP_A>` for the NAT gateway and `<PUBLIC_IP_B>` for the public instance, so the file still shows which address is which; resource IDs are left as they are. Review: the masked file was read in full by a person before it was committed, because a masking script is not a review. The header of the evidence file states what was masked and what was not.

---

## Production Readiness

**Q32. What would you change before real workloads use this network?**

In the order of what hurts first:

- **One NAT gateway per zone**, with a private route table per zone, so the loss of one zone does not cut off the other ([Example: VPC with servers in private subnets and NAT](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-example-private-subnets-nat.html)).
- **Gateway endpoints** for the AWS services in use, to keep that traffic off the NAT gateway.
- **VPC Flow Logs**, to have a record of the traffic ([VPC Flow Logs](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs.html)).
- **Network ACLs of our own** where a second layer is wanted.
- **Remote state** with locking.
- **Public subnets that do not hand out public addresses**, if they hold only load balancers and NAT gateways.

None of these is in the code today. `docs/design-decisions.md` says so in decisions 1, 5, 8 and 11.

---

**Q33. This project keeps state locally. Why, and what is the production answer?**

Local state fits one person applying and destroying in one sitting, and a remote backend would need resources of its own that exist before the project and outlive it. The local backend keeps state in a file on disk and locks it with system APIs, which protects one machine and not a team ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)). For shared use the answer is a remote backend with locking and encryption, for example Amazon S3 with its `use_lockfile` argument ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)). This build showed why state deserves care even locally: one stray command rewrote the state file and made a reviewed plan out of date. `docs/design-decisions.md`, decision 8.

---

**Q34. How would you run this for dev, staging and production, and what changes if it becomes a module?**

One copy of the code, one state per environment, and the differences in variables. The seven variables already carry everything that differs: the Region, the zones, the VPC range, the two subnet lists and the name prefix, which also becomes the `Project` tag. Each environment gets its own ranges so that the VPCs can be connected later without overlap, and its own `project_name` so that tags and the cleanup checks tell the environments apart. The test fixture stays behind its switch: on for the first deployment of an environment, to prove it, and off afterwards. Before doing this I would replace the position-matched lists by a map (Q9), because production subnets tend to need properties of their own. As a module the folder keeps its resources, variables and five outputs, which are what a caller building on this network needs. The provider block moves to the caller, and with it the default tags; and zones are looked up or passed as zone IDs when the module must run in several Regions ([AZ IDs](https://docs.aws.amazon.com/global-infrastructure/latest/regions/az-ids.html)).

---

## DevOps and Platform Engineering

**Q35. "The apply succeeded" and "it works" are different claims. How did you separate them here?**

By three kinds of evidence, each named for what it proves. The apply's summary proves resources were created: 18 added (evidence section 1). Inspection proves how they are connected: the route tables, their associations, the NAT gateway's state (section 2, I1 to I4). Behavior proves that traffic passes: instances that report the address they are seen from (section 3, B1 and B3). The cleanup after the destroy is a fourth kind, and the file has exactly those four sections.

**Evidence of One Deployment**

```mermaid
flowchart LR
    A["Apply: 18 added"] --> B["Inspection: I1 to I4"]
    B --> C["Behavior: B1, B2, B3"]
    C --> D["Destroy: 18 destroyed"]
    D --> E["Cleanup: 14 account checks at 0"]
```

---

**Q36. How do you know a destroy really removed everything?**

Not from "Destroy complete" and not from an empty state alone. A failed apply can leave resources the state does not list, and not every resource can be found by a tag. After the destroy, fourteen read-only checks ran against the account itself, each returning a count: NAT gateways not in the state deleted, Elastic IPs, network interfaces in the VPC, instances, the fixture's security group, volumes, and subnets, route tables, internet gateways and VPCs by tag, by range and in total. All fourteen were 0 at the first read and the state listed no resource (evidence section 4, block CLEANUP). The NAT gateway and the Elastic IP come first on that list because they are what keeps charging.

---

**Q37. What did this deployment cost, and how do you control the cost of a lab like this?**

About 0.06 USD for about 20 minutes, by calculation from the rates and the recorded times; the table is in step 10 of `docs/setup-guide.md`. The NAT gateway is most of it, because each partial hour is billed as a full hour ([Amazon VPC pricing](https://aws.amazon.com/vpc/pricing/)). The controls were process, not tooling. The rate per hour and a time limit were approved before the apply. Every script for the apply, the evidence, the destroy and the cleanup was written before anything was created. And the destroy ran in the same sitting. The figure is a calculation and not a bill, and I say so wherever I quote it.

---

**Q38. Why did you rehearse the read commands against an empty Region before the apply?**

Because of a mistake earlier in the same build. A check had been tested against stand-ins for the AWS CLI, passed, and then failed on the real CLI: it used options the command does not have. A stand-in tests the logic of a script, not the command line it builds. So before the paid window opened, every AWS read that the evidence capture and the cleanup would make was run once against the empty Region, where a refused command costs nothing. During the window all of them worked at the first attempt, and the evidence was captured in one run (evidence sections 2 to 4). With a NAT gateway billing by the started hour, a debugging session after the apply is the expensive place to find a typing mistake.

---

**Q39. The first evidence file said "18 added" and nothing more. Why was that not enough, and what changed?**

A count does not say which resources. A reviewer could not tell from the file that the 18 created were the 18 planned, or that the 18 destroyed were the same ones. So the addresses were added to both blocks by script, from the deployment's own saved outputs: the list the saved plan held, and the list `terraform state list` returned before the destroy. The two lists are independent, and their being the same 18 is the point. The file's header says that the lines were added after the first review, and each block names its source (evidence section 1, block APPLY, and section 4, block DESTROY). The stronger capture is to list the state directly after the apply and directly before the destroy, so that both lists come from the state.

---

**Q40. How would you put this deployment into a pipeline?**

The stages already exist as steps; a pipeline would run them in the same order.

1. `terraform fmt -check` and `terraform validate` on every change.
2. Plan with `-out` and `-input=false`, the plan file as the artifact ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)).
3. An approval of the plan's resource list and its cost, by a person.
4. Apply of that saved file.
5. Inspection and behavior checks as a stage of their own, their output kept as a masked artifact.
6. For an ephemeral environment: destroy, then the account-level cleanup checks, and the pipeline fails if any count is not 0.

**Pipeline for an Ephemeral Environment**

```mermaid
flowchart TD
    A["fmt and validate"] --> B["plan -out"]
    B --> C{"Approve resources and cost"}
    C -->|Approved| D["apply the saved plan"]
    C -->|Rejected| X["Stop"]
    D --> E["Inspection and behavior checks"]
    E --> F["destroy"]
    F --> G{"Cleanup counts all 0?"}
    G -->|Yes| H["Pass"]
    G -->|No| I["Fail and alert"]
```
