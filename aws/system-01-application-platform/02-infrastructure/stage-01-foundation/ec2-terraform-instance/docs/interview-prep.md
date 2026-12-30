# Interview Questions: EC2 Terraform Instance

DevOps-level interview questions on Amazon EC2 instances, their images, network access and metadata, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/ec2-terraform-instance-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational EC2 Concepts

**Q1. What is an EC2 instance, and what does this project create?**

An instance is a virtual server in Amazon EC2. It is launched from an image, has a type, sits in a subnet and is guarded by security groups. This project creates two resources in `main.tf`: one security group and one instance. It reads two more things and does not create them: the default VPC and the image. The state of the deployment listed exactly the two resources (evidence section 1, block APPLY).

---

**Q2. What is an AMI, and what does its name tell you?**

An Amazon Machine Image is the template an instance starts from: its operating system and the snapshots its volumes are made of. An Amazon Linux 2023 name holds the family, the version with the release build date, the kernel and the architecture ([AL2023 on Amazon EC2](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html)). Deployment-01 used `al2023-ami-2023.12.20261219.0-kernel-6.18-x86_64` (evidence section 2, block I2). An image ID belongs to one Region: asked for in another, EC2 answers `InvalidAMIID.NotFound` ([Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)).

---

**Q3. What does the instance type decide, and why `t3.micro` here?**

The type sets the processor, the memory and the architecture, and so the price. `t3.micro` is a small burstable type, enough for a script that runs for seconds (`docs/design-decisions.md`, decision 7). It is a variable in `variables.tf`, and its description says that the type must be x86_64, because the image filter asks for that. Changing it is not free of effect: the provider stops and starts the instance ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)), and the public address changes with that ([Troubleshoot changing the instance type](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshoot-change-instance-type.html)).

---

**Q4. What is the difference between stopping and terminating an instance?**

A stopped instance can be started again; a terminated one is gone. What stays behind differs as well.

| | Stop | Terminate |
|---|---|---|
| Root volume on Amazon EBS | Stays ([How EC2 instance stop and start works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-stop-start-works.html)) | Deleted by default when it was attached at launch ([How instance termination works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-termination-works.html)) |
| Public IPv4 address | Released, a new one at the next start ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)) | Released ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)) |
| Private IPv4 address | Stays ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)) | Released ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)) |
| Instance usage | Not billed while stopped ([Amazon EC2 instance state changes](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-lifecycle.html)) | Ends; a volume that is kept goes on costing ([How instance termination works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-termination-works.html)) |

The volumes of a stopped instance still exist, and so does their cost. In this project the root volume is deleted with the instance (evidence section 2, block I4), and after the destroy it was absent (evidence section 4, block CLEANUP).

---

**Q5. What does this project cost while it exists?**

Three things by time: the instance, its public IPv4 address and its root volume. The rates the deployment was planned with, and their source, are in `docs/setup-guide.md`, step 10. The point to make is the second one: the address costs about half as much as this small instance itself, and AWS charges for every public IPv4 address, those of running instances included ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)). Nothing is left after the destroy, and the cleanup proves it for each part by its ID (evidence section 4, block CLEANUP).

---

## The Image and the Startup Script

**Q6. Why does the code look the image up and not hold its ID?**

Because an ID ages. The earlier code held the ID of an Amazon Linux 2 image, a system that has reached its end of support ([Amazon Linux 2023 FAQs](https://aws.amazon.com/linux/amazon-linux-2023/faqs/)). An Amazon Linux 2023 image is deprecated 90 days after its release ([AL2023 on Amazon EC2](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html)). The data source in `main.tf` asks for the newest image of one owner, one family, one kernel line and one architecture (`docs/design-decisions.md`, decision 3).

---

**Q7. `most_recent = true` means the image can change under you. How do you live with that?**

By saying where it is fixed. Between the review and the apply the saved plan holds the image, so what was reviewed is launched. Between two plans it can change, and then the plan shows it. That is fine for an instance that lives an hour. For a fleet I would pass a tested image ID in as a variable. Pinning the full image name in the filter is not a lasting answer: the data source leaves deprecated images out by default ([aws_ami](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/ami)), so the name stops matching.

**Where the Image Is Fixed**

```mermaid
flowchart LR
    A[Name pattern in main.tf] -->|terraform plan| B[Newest image found]
    B --> C[Saved plan holds its ID]
    C -->|review, then apply| D[Instance runs that image]
    A -->|a later plan| E[Perhaps a newer image]
    E --> F[The plan shows the change]
```

---

**Q8. What is user data, and when does it run?**

A script or a set of cloud-init directives given to the instance at launch. On Linux it runs as root, and by default only at the first launch. It may be 16 KB before encoding ([Run commands when you launch an EC2 instance with user data input](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)). In this project it is a short shell script in `main.tf` that makes two requests and writes one line to the console (`docs/design-decisions.md`, decision 8).

---

**Q9. You change `user_data` and apply. What happens?**

Less than most people expect. By default the provider stops and starts the instance; it does not replace it ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). And on Linux the changed script is not run at that start ([Run commands when you launch an EC2 instance with user data input](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)). So the apply succeeds and the new script has done nothing. The answer is `user_data_replace_on_change = true`, or `terraform apply -replace=aws_instance.ec2_instance` for one time. The case is in section 5 of `docs/troubleshooting.md`.

---

**Q10. How did you prove that the instance works, without logging in to it?**

It reported by itself. The startup script wrote one labelled line to the console, and the AWS CLI read it from outside: Amazon Linux 2023, status 301 from an HTTPS endpoint, status 401 from the metadata service (evidence section 3, block B2). Status 301 is a redirect; what counts is that an answer came back over the internet.

| Claim | Proven by | Evidence |
|---|---|---|
| It was created | The apply summary and the state list | Section 1, block APPLY |
| It is configured as written | Six reads of its settings | Section 2, blocks I1 to I6 |
| It came up | The system and the instance status check | Section 3, block B1 |
| Its script ran, and it has a way out | The line on the console | Section 3, block B2 |
| It has no way in on port 22 | A connection attempt with a control | Section 3, block B3 |

---

**Q11. What do the status checks tell you, and what do they not?**

The system check watches the AWS side: power, network and host. The instance check watches the instance's own software and network configuration. A third looks at the attached EBS volumes ([Status checks for Amazon EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/monitoring-system-instance-status-check.html)). In deployment-01 the first two read `ok` (evidence section 3, block B1). None of them says that an application works. For that EC2 has an application status check that you set up yourself for HTTP or HTTPS ([Status checks for Amazon EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/monitoring-system-instance-status-check.html)); this project has no application, and its own proof is the console line.

---

## Network Access

**Q12. What is a default VPC, and why does the code read it with a data source?**

It is a ready network: a public subnet in each Availability Zone and an internet gateway ([Default VPCs](https://docs.aws.amazon.com/vpc/latest/userguide/default-vpc.html)). The trap is to take it for granted. It can be deleted and made again ([Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)), and the Region of this project had none before the deployment (`docs/troubleshooting.md`, Issues Faced During Implementation). With the data source in `main.tf` a missing one stops the plan and not the apply (`docs/design-decisions.md`, decision 1).

---

**Q13. How does a security group differ from a network ACL?**

By level, by the kind of rule and by memory ([Infrastructure security in Amazon VPC](https://docs.aws.amazon.com/vpc/latest/userguide/infrastructure-security.html)):

| | Security group | Network ACL |
|---|---|---|
| Works at | The instance | The subnet |
| Rules | Allow only | Allow and deny |
| Evaluation | All rules are looked at | In ascending order, until one matches |
| Return traffic | Allowed by itself | Has to be allowed by a rule |

This project uses a security group of its own (evidence section 2, block I3) and leaves the network ACL of the default VPC as it is: `main.tf` names none.

---

**Q14. The group has no inbound rule. How can the answer to an outgoing request come back?**

Because security groups are stateful. They track connections, so the response to a request the instance sent is let in whatever the inbound rules say ([Amazon EC2 security group connection tracking](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/security-group-connection-tracking.html)). Deployment-01 shows both halves: the instance got its answer over HTTPS (evidence section 3, block B2), and a connection from outside got none (evidence section 3, block B3).

**One Group, Two Directions**

```mermaid
flowchart LR
    I[Instance] -->|HTTPS request, outbound rule| E[EC2 endpoint]
    E -->|answer, let in as tracked| I
    O[A machine outside] -->|new connection to port 22| G{Inbound rule?}
    G -->|none| X[No answer]
```

---

**Q15. Port 22 gave no answer. What exactly does that prove, and why was there a control?**

That a new connection to port 22 from one machine on the internet did not get through. No answer can have other reasons: the instance is not up yet, or the network of the tester blocks port 22. So the check ran after the status checks had passed, and the same machine first connected to another host on port 22 (evidence section 3, blocks B1 and B3). It does not test other ports. That none of them is open is shown by the empty rule list (evidence section 2, block I3).

---

**Q16. Somebody needs a shell on this instance. What do you offer?**

Not an open port 22. Session Manager gives a shell without inbound ports, bastion hosts or SSH keys ([AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)). It needs an IAM role with the policy `AmazonSSMManagedInstanceCore` on the instance ([Connect to your Amazon EC2 instance using Session Manager](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-with-systems-manager-session-manager.html)), which this project does not have. If SSH is a must, the rule names the one range it is for. The key is then a key pair, or one that EC2 Instance Connect pushes for 60 seconds under an IAM permission ([EC2 Instance Connect tutorial](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-connect-tutorial.html)). The options are compared in `docs/design-decisions.md`, decision 2.

---

**Q17. Where does the public address come from, and when would you use an Elastic IP address?**

From the subnet. The code does not mention an address (`docs/design-decisions.md`, decision 6), and the default subnet assigns one at launch (evidence section 2, block I1). It belongs to Amazon's pool: it is released at a stop or a termination and cannot be used again ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)). An Elastic IP address is for the case that something outside has to rely on a fixed address ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)). For a web application I would rather put a load balancer in front and give the instances no public address at all.

---

**Q18. Public or private subnet: where does a production instance belong?**

In a private one, unless it has to be reached directly. AWS says to use private subnets for instances that should not be accessed directly from the internet, with a bastion host or a NAT gateway for internet access from them ([Infrastructure security in Amazon VPC](https://docs.aws.amazon.com/vpc/latest/userguide/infrastructure-security.html)). In this project the subnet is public because the default VPC has no other kind (`docs/design-decisions.md`, decision 1), and the closed security group carries the protection alone. In production there would be two layers.

**A Layout for Production**

```mermaid
flowchart TD
    U[Users] --> LB[Load balancer, public subnet]
    LB --> A[Instances, private subnet]
    A -->|outbound only| N[NAT gateway, public subnet]
    N --> W[Internet]
```

---

## CPU Credits and Storage

**Q19. What does `unlimited` mean for a T3 instance, and can it surprise you on the bill?**

A burstable instance earns credits while it is below its baseline and spends them above it. In unlimited mode it can go on above the baseline when the credits are used up. If the average over 24 hours is above the baseline, the excess is charged per vCPU-hour ([Unlimited mode concepts for burstable performance instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-unlimited-mode-concepts.html)). T3 launches in this mode by default, and deployment-01 read it back as `unlimited` although the code says nothing (evidence section 2, block I6). So yes: a process that never rests costs extra here, and nothing in the code warns of it (`docs/design-decisions.md`, decision 7).

---

**Q20. Is the disk encrypted, and with whose key?**

Yes, because `main.tf` says so. The provider's default for `encrypted` is `false` ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). No key is named, so Amazon EBS uses the AWS managed key `aws/ebs` ([How Amazon EBS encryption works](https://docs.aws.amazon.com/ebs/latest/userguide/how-ebs-encryption-works.html)). The volume read back as encrypted (evidence section 2, block I4). With that key there is no key policy of your own; when the data needs one, a customer managed key is named in the code (`docs/design-decisions.md`, decision 5). An account can also turn encryption on by default for a Region, and then it cannot be left out for a single volume ([Enable Amazon EBS encryption by default](https://docs.aws.amazon.com/ebs/latest/userguide/encryption-by-default.html)).

---

## Terraform Patterns

**Q21. How does Terraform know the order here?**

From the references. The group takes its VPC from the data source, and the instance takes the image from the other data source and the group's ID from the resource. HashiCorp recommends such expression references over `depends_on` where they are possible ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)). At the destroy the order is turned round: the instance goes first, because AWS does not delete a group that is in use.

**Dependencies in `main.tf`**

```mermaid
flowchart TD
    V[data.aws_vpc.default] --> G[aws_security_group.ec2_security_group]
    M[data.aws_ami.amazon_linux] --> I[aws_instance.ec2_instance]
    G --> I
```

---

**Q22. Why is the security group a resource of its own, and why are its rules inside it?**

A group is an object of its own in AWS and can serve several instances, so the instance only refers to it. The rules are inside it in this project because there is one, and because `ingress = []` says in one line that no inbound rule may exist: the provider does not remove managed rules when the argument is only left out ([aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)). The provider's own advice is a separate resource per rule, and it warns not to mix the two forms ([aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)). With more than a rule or two I would follow it (`docs/design-decisions.md`, decision 2).

---

**Q23. What do `versions.tf` and the lock file each do, and why are the files split at all?**

`versions.tf` sets the limits: Terraform `>= 1.5.0` and the AWS provider `~> 5.0`, which lets only the last named part of the version increase ([Version constraints](https://developer.hashicorp.com/terraform/language/expressions/version-constraints)). The lock file records the version that was selected, so that Terraform makes the same decision again, and it belongs in version control ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS). The split into files is for people: Terraform reads all of them together, and a reviewer finds each concern in its place (`docs/architecture.md`, Terraform File Responsibilities).

---

**Q24. Why save the plan to a file?**

So that what was reviewed is what is applied. `terraform apply` with a plan file does not ask again and takes the file as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). Here that matters more than usual: a plan made again could pick another image. What the review looked for is in `docs/setup-guide.md`, step 5: no inbound rule, the type, the token, the encryption and the image.

**One Reviewed Plan, Applied as It Is**

```mermaid
flowchart LR
    A[terraform plan with -out] --> B[Plan file: 2 to add]
    B --> C[Review: rules, image, token, encryption]
    C --> D[terraform apply of the plan file]
    D --> E[Inspections and behavior checks]
    E --> F[terraform destroy, then the cleanup checks]
```

---

**Q25. The root volume is not a resource in the code. How did it get its tags, and why no `Name`?**

Through the provider. Its `default_tags` are applied to the instance and to its volumes, while the tags written on the instance are not passed to the volumes ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). `Name` is written on the instance in `main.tf`, the other three come from `provider.tf`. The read shows four tags on the instance and three on the volume (evidence section 2, block I5). It matters at cleanup: a search by the `Project` tag finds a volume that was left behind (`docs/design-decisions.md`, decision 9).

---

**Q26. What are the outputs for, and is `public_ip` a good one to have?**

They hand values to people, scripts and other configurations without a search. `docs/setup-guide.md` uses `terraform output -raw instance_id` for every later command, and `public_ip` for check B3. The second needs care: the address lands in every terminal log and in the state. In the evidence file it is masked (evidence section 1, block OUTPUTS). In a pipeline I would keep it out of the log. The state holds it either way, and local state is a plaintext file ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)).

---

**Q27. What does Terraform keep in state, and what if this state were lost?**

The mapping between the addresses in the code and the real resources ([Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose)). Without it the instance runs on and costs money, and the next plan wants to create another. The way back is to find both by the `Project` tag and bring them in with `import` blocks, shown in sections 6 and 7 of `docs/troubleshooting.md`. The same can happen without a lost file: an apply that is ended while AWS launches the instance can leave one that no state lists.

---

**Q28. What is drift, and which drift would Terraform see in this project?**

Drift is a difference between the real resource and the code that comes from a change outside Terraform. A plan first reads the current state of the existing objects and then compares it with the configuration ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). What it can compare is what the code declares.

| Change made by hand | Seen by a plan? | Why |
|---|---|---|
| An inbound rule added to the group | Yes | `ingress = []` is written in `main.tf` |
| The token of the metadata service made optional | Yes | `http_tokens` is written in `main.tf` |
| The CPU credit option set to `standard` | No | It is not in the code, and the provider detects drift of it only then ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)) |
| Something changed on the disk | No | Terraform looks at the resource and not into it |

The first row is why an empty list stands in the code. Deployment-01 made no change by hand, so this answer rests on the code and the linked pages and not on evidence.

---

## Security

**Q29. What is IMDSv2, and what did the 401 show?**

The instance metadata service tells software on the instance about it, and hands out the temporary credentials of its role if it has one. In version 2 a caller first asks for a token and sends it with each request. `main.tf` requires that (`docs/design-decisions.md`, decision 4). The startup script then asked once without a token and got 401 (evidence section 3, block B2). So the setting was not only read back but tried. It matters because a flaw that makes an application fetch a URL for a stranger can usually send only a simple request.

---

**Q30. The provider's page says the hop limit defaults to 1. You measured 2. Who is right?**

Both, about different things. The hop limit is the number of network hops the token response may make. When neither the launch nor the account sets it, an image with `imds-support` set to `v2.0` makes it 2 ([Configure the Instance Metadata Service options](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html)), and Amazon Linux 2023 is such an image ([Transition to using Instance Metadata Service Version 2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-metadata-transition-to-version-2.html)). The instance read back 2 (evidence section 2, block I4). The lesson is to read a value that the code does not set, and to set it once it matters (`docs/design-decisions.md`, decision 4).

---

**Q31. The instance has no instance profile. When would it get one, and what would be in it?**

When something on it has to call AWS. The profile is the container for an IAM role, and the software gets temporary credentials from it, so that no access key lies on the disk ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)). The role gets the actions that one application needs, on the resources it needs, and nothing with a wildcard for convenience. Until then the best permission is none: deployment-01 read back no profile (evidence section 2, block I6).

---

**Q32. How do you give a password to an instance like this?**

Not through `user_data`. It is an attribute of the instance, and whoever may describe the instance's attributes can read it ([Run commands when you launch an EC2 instance with user data input](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)). Not through a variable either, because plan and state hold resource attributes, and local state is a plaintext file ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). The instance gets a role that may read one secret from a secret store, and fetches it at run time. This project has no secret; its script holds none, and the line it writes holds status codes only (`docs/design-decisions.md`, decision 8).

---

**Q33. What did you do to keep the attack surface small, and does that make the project compliant?**

No way in, no key, no role, a token for the metadata, an encrypted disk, and a supported system (`docs/design-decisions.md`, decisions 2, 3, 4 and 5). What is still open is the way out: the outbound rule allows everything, which is convenient and more than the script needs. As for compliance: no claim. The checks show one instance at one moment (evidence section 2, blocks I1 to I6). An auditor asks for rules that hold and records over time, and those would come from services outside this project.

---

## Production Readiness

**Q34. What would you change before this runs something real?**

In this order: a subnet of a VPC made for it, private where possible (decision 1); Session Manager in place of no access at all (decision 2); a tested image passed in by ID (decision 3); an instance role for the application, and with it a hop limit set in the code (decision 4); remote state (decision 10). And one change of thinking: not one instance but a group that can lose one. The decisions are in `docs/design-decisions.md`.

---

**Q35. This project keeps state locally. Why, and what is the production answer?**

Locally because one person applies and destroys it in one sitting (`docs/design-decisions.md`, decision 10). The local backend locks the state with system APIs on the local file system ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)), which helps nobody on another machine. The production answer is a remote backend with locking and encryption. The S3 backend locks with `use_lockfile`, and HashiCorp highly recommends Bucket Versioning on the state bucket, so that the state can be recovered after an accident ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)).

---

**Q36. How would you run this for dev, staging and production?**

One configuration, one state per environment, and one variable definition file for each. `aws_region`, `project_name` and `instance_type` are variables in `variables.tf` already, and the names and the `Project` tag follow `project_name`, so two copies do not collide in one VPC (`docs/design-decisions.md`, decision 9). A `-var` option on the command line takes precedence over a file ([Use input variables to add module arguments](https://developer.hashicorp.com/terraform/language/values/variables)). Terraform workspaces also keep one state per copy, but HashiCorp says they are not appropriate where separate credentials and access controls are needed ([State: Workspaces](https://developer.hashicorp.com/terraform/language/state/workspaces)). The network would have to become a variable first: with the default VPC all environments would share one.

---

**Q37. How would you turn this into a module, and is it worth it?**

Move the two resources into a folder of their own and make what varies the interface: the VPC, the subnet, the image ID, the type and the name. The data sources stay with the caller, so that the module does not decide about the network. The `provider` block does not move either: a module meant to be shared must not hold one ([Providers Within Modules](https://developer.hashicorp.com/terraform/language/modules/develop/providers)).

```hcl
module "app_server" {
  source        = "../modules/ec2-instance"
  project_name  = "<name>"
  subnet_id     = "<subnet-id>"
  ami_id        = "<image-id>"
  instance_type = "t3.micro"
}
```

This is an example; the repository has no such module folder. The caller reads the results as `module.app_server.instance_id` ([module block reference](https://developer.hashicorp.com/terraform/language/block/module)). For an instance that already runs, a `moved` block tells Terraform about the new address, so that it does not destroy and create it again ([Refactor modules](https://developer.hashicorp.com/terraform/language/modules/develop/refactoring)). HashiCorp advises against modules that only wrap a single resource ([Creating Modules](https://developer.hashicorp.com/terraform/language/modules/develop)). A closed instance with its group, token and encryption is a little more than that, and it pays off with the second caller.

---

## DevOps and Platform Engineering

**Q38. How would you put a change to this instance into a pipeline?**

Plan and apply as two steps with a review between them. The pipeline runs `terraform init -lockfile=readonly`, which leaves the lock file unchanged and still verifies the checksums ([terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)), then `terraform fmt -check`, `terraform validate` and `terraform plan` with `-input=false` and `-out` ([terraform plan](https://developer.hashicorp.com/terraform/cli/commands/plan)). A person, or a policy check, reads the plan; here that means any inbound rule, the image and any line that would replace the instance. The apply step runs that file and nothing else ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). After it, the three checks of `docs/setup-guide.md`, step 8, run as a gate.

**From Change to Proof**

```mermaid
flowchart TD
    P[Pull request] --> V[fmt, validate]
    V --> L[plan, saved as a file]
    L --> R{Review of the plan}
    R -->|rejected| P
    R -->|approved| A[apply of that file]
    A --> C[Checks B1, B2 and B3]
```

---

**Q39. How would you monitor this instance?**

From outside first. EC2 sends metrics such as `CPUUtilization` to CloudWatch, by default with one data point for 5 minutes, and for 1 minute with detailed monitoring ([CloudWatch metrics that are available for your instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/viewing_metrics_with_cloudwatch.html)). An alarm on the status check metrics, `StatusCheckFailed_System` and `StatusCheckFailed_Instance`, says that the host or the instance has a problem ([Status checks for Amazon EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/monitoring-system-instance-status-check.html)). For a T3 instance in unlimited mode I would add `CPUSurplusCreditsCharged`, because it shows the extra cost ([Unlimited mode concepts for burstable performance instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-unlimited-mode-concepts.html)). What the operating system knows, such as free disk space and logs, needs an agent on the instance and with it a role. `main.tf` declares no alarm: what this project has is a check at one moment (evidence section 3, block B1).

---

**Q40. The load grows. Do you make the instance larger, or do you add more, and what changes in the code?**

Larger is one variable and a pause: a new `instance_type` stops and starts the instance ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). It ends at the largest type and leaves one point of failure. More is a different design: a launch template that holds what `aws_instance` holds here, and an Auto Scaling group over several zones that starts instances from it. A launch template and not a launch configuration, which AWS strongly recommends not to use ([AWS::AutoScaling::LaunchConfiguration](https://docs.aws.amazon.com/AWSCloudFormation/latest/UserGuide/aws-resource-autoscaling-launchconfiguration.html)). This project is ready for that in one respect: nothing on the instance is kept, it needs no login, and it reports by itself that it came up (`docs/design-decisions.md`, decision 8).
