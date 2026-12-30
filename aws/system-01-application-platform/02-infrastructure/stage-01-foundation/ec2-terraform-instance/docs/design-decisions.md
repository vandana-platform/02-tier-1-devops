# Design Decisions: EC2 Terraform Instance

This document records the key design decisions made during the implementation of the EC2 Terraform Instance module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. The Default VPC, Read and Not Created

**Decision:** `main.tf` reads the default VPC with the data source `aws_vpc.default` and puts the security group in it. It names no subnet, so the instance goes to a default subnet of the same VPC.

**Rationale:**
- The project is about one instance and not about a network. A default VPC already has a public subnet in each Availability Zone and an internet gateway ([Default VPCs](https://docs.aws.amazon.com/vpc/latest/userguide/default-vpc.html)).
- An account does not always have one. A default VPC can be deleted and made again ([Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)). With the data source a missing one stops the plan, before anything is created. That was the case here: the Region had none, and one was made with a single call outside Terraform before the plan (`docs/troubleshooting.md`, Issues Faced During Implementation).
- In deployment-01 the instance was in a default subnet of the default VPC, in the zone `us-east-1c` (evidence section 2, block I1).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No network code, and a clear stop when the VPC is missing | A resource the project depends on is outside its state, and a destroy leaves it in place |
| EC2 picks a zone, so the code is not tied to one | It can pick a zone that does not offer the type, and the launch then fails with `Unsupported` ([Troubleshoot Amazon EC2 instance launch issues](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshooting-launch.html)) |
| Works in every Region that has a default VPC | Every subnet is public, which does not suit a workload that should not be reached from the internet |

**When to change:** For anything beyond a lab. Give the instance a subnet of a VPC made for it, as a variable. A private subnet is the place for an instance that should not be reached directly from the internet ([Infrastructure security in Amazon VPC](https://docs.aws.amazon.com/vpc/latest/userguide/infrastructure-security.html)).

---

## 2. No Inbound Rule, No Key Pair, No Instance Profile

**Decision:** The security group in `main.tf` has `ingress = []`, and the instance has no `key_name` and no `iam_instance_profile`. There is no way in, and the instance holds no AWS permissions.

**Rationale:**
- The checks do not need a login. The instance reports by one console line (decision 8). An earlier version of the code opened port 22 to every address and had no key pair; no check used the port, and anybody could try it.
- The empty list is written out. The provider does not remove managed rules when the argument is only left out, and names `ingress = []` as the way to remove them ([aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)).
- An instance profile is the container for a role an instance can use ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)). Nothing on this instance calls AWS with credentials, so a role would be a permission without a use.
- In deployment-01 the group had no inbound rule (evidence section 2, block I3), the instance had no key pair and no profile (evidence section 2, block I6), and port 22 gave no answer (evidence section 3, block B3).

**Comparison: ways into an instance:**

| Way | What has to be open | What has to be managed | Source |
|---|---|---|---|
| None, as here | Nothing | Nothing; the instance is replaced and not repaired | `main.tf` |
| Session Manager | No inbound port | An IAM role with the policy `AmazonSSMManagedInstanceCore` on the instance | [AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html), [Connect to your Amazon EC2 instance using Session Manager](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-with-systems-manager-session-manager.html) |
| SSH from a known range | Port 22 to that range | A key pair and the list of addresses | [Amazon EC2 security groups for your EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-security-groups.html) |
| EC2 Instance Connect | Port 22 to the address range of the service or to your own | An IAM permission to push a public key, which stays for 60 seconds; no key pair | [EC2 Instance Connect tutorial](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-instance-connect-tutorial.html) |
| SSH from everywhere | Port 22 to `0.0.0.0/0` | A key pair, and whatever knocks on the port | [Amazon EC2 security groups for your EC2 instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-security-groups.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing outside can open a connection | Nobody can look inside a running instance; the console output is all there is |
| No key to store, rotate or lose | Access later means a change of the code |
| The rules are read in one block of `main.tf` | The provider advises against rules written inside the group and prefers a resource of its own for each rule ([aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)) |

**Production mitigations:**
1. Session Manager for a shell, which needs no inbound port, no bastion host and no SSH key ([AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)).
2. An instance profile with only the actions the application needs, once there is an application.
3. Rules as separate resources, `aws_vpc_security_group_ingress_rule` and `aws_vpc_security_group_egress_rule`, once there are several.

---

## 3. The Image Is Looked Up

**Decision:** `main.tf` finds the image with the data source `aws_ami.amazon_linux`: the newest image owned by Amazon whose name matches `al2023-ami-2023.*-kernel-6.18-x86_64`.

**Rationale:**
- Amazon Linux 2 has reached its end of support, and AWS asks its users to move to Amazon Linux 2023 ([Amazon Linux 2023 FAQs](https://aws.amazon.com/linux/amazon-linux-2023/faqs/)). The earlier code held the ID of an Amazon Linux 2 image.
- An Amazon Linux 2023 image is deprecated 90 days after its release ([AL2023 on Amazon EC2](https://docs.aws.amazon.com/linux/al2023/ug/ec2.html)). A fixed ID ages, and it is valid in one Region only. The lookup follows both.
- The name says what is wanted: the family, the kernel line and the architecture. A minimal image or another kernel does not match.
- In deployment-01 it found `al2023-ami-2023.12.20261219.0-kernel-6.18-x86_64` (evidence section 2, block I2).

**Comparison: three ways to name an image:**

| Way | Same image every time | Keeps up with releases | Source |
|---|---|---|---|
| Newest match of a name pattern, as here | No | Yes | [aws_ami](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/ami) |
| One full image name in the filter | Yes, until it is deprecated: the data source leaves deprecated images out by default | No | [aws_ami](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/ami) |
| A literal image ID | Yes, in one Region | No | [Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A new instance starts with the current release | Two plans on two days can name two images |
| Works in another Region without an edit | A faulty release would be picked as well, so the image name belongs in the review of the plan |

**When to change:** When several instances must be equal, or a release has to be tested first. Then pass the tested image ID in as a variable. The saved plan already fixes the image between the review and the apply (`docs/setup-guide.md`, steps 5 and 6).

---

## 4. A Token for the Metadata Service

**Decision:** `main.tf` sets `http_tokens` to `required` in `metadata_options`. It does not set the hop limit.

**Rationale:**
- With the token required, a request in the old form, without one, is refused. In deployment-01 the instance tried it on itself and got the status 401 (evidence section 3, block B2).
- Amazon Linux 2023 images ask for the token anyway, because they carry `ImdsSupport = v2.0` ([Transition to using Instance Metadata Service Version 2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/instance-metadata-transition-to-version-2.html)). An account setting comes before the image, and the launch comes before both ([Configure the Instance Metadata Service options](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html)). Written in the code, the setting holds with any image and in any account.
- The hop limit is the number of network hops the answer with the token may make ([Configure the Instance Metadata Service options](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html)). It was 2 (evidence section 2, block I4), because the image gives it: an image with `v2.0` sets it to 2 when neither the launch nor the account does ([Configure the Instance Metadata Service options](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html)). The provider's page names 1 as its default ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)), so this is a value to read and not to assume.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A process that can only send a simple request cannot read the metadata | Software that knows only the old form fails on this instance |
| The setting is visible in the code and in a plan | The hop limit depends on the image and the account, and the code does not show it |

**When to change:** Set `http_put_response_hop_limit` as well once the instance holds a role: to 1 when no container needs the metadata, and higher when one does, because a limit of 1 can cause problems in a container environment ([Configure the Instance Metadata Service options](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html)).

---

## 5. An Encrypted gp3 Root Volume

**Decision:** `main.tf` sets `volume_type` to `gp3` and `encrypted` to `true` in `root_block_device`. The size comes from the image.

**Rationale:**
- `encrypted` defaults to `false` in the provider ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). Without encryption by default in the account, encryption is a choice made for each volume ([Create an Amazon EBS volume](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-volume.html)). Here the code makes it.
- No key is named, so Amazon EBS uses the AWS managed key with the alias `aws/ebs` ([How Amazon EBS encryption works](https://docs.aws.amazon.com/ebs/latest/userguide/how-ebs-encryption-works.html)). It belongs to AWS, and a destroy does not remove it.
- In deployment-01 the volume read back as gp3, 8 GiB, encrypted and deleted with the instance (evidence section 2, block I4), and it was gone after the destroy (evidence section 4, block CLEANUP).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Data at rest is encrypted, whatever the account's default is | With the AWS managed key there is no key policy of your own |
| No size to maintain in the code | A later image with a larger root volume changes the size and the cost |
| The volume gets the default tags, so a cleanup finds it | It has no `Name`, because the instance's tags are not applied to volumes ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)) |

**When to change:** When the data needs its own access rules. Then name a customer managed key with `kms_key_id`. A change of the key or of `encrypted` replaces the instance ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)). For a whole account, turn on encryption by default, which holds for one Region at a time ([Enable Amazon EBS encryption by default](https://docs.aws.amazon.com/ebs/latest/userguide/encryption-by-default.html)).

---

## 6. The Public Address Is Not Declared

**Decision:** `main.tf` does not set `associate_public_ip_address`. The default subnet decides, and it assigns a public IPv4 address.

**Rationale:**
- In a default VPC an instance gets a public IPv4 address by default ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)). In deployment-01 the subnet read back as assigning one (evidence section 2, block I1), and the instance had one (evidence section 2, block I6).
- The startup script has to reach an HTTPS endpoint. With a public address it can do so through the internet gateway of the default VPC. Without one it would need another way out, such as a NAT gateway, and that is a resource of its own.
- The address opens nothing by itself: what may come in is decided by the security group (decision 2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Outbound access with no further resource | The address is charged for as long as the instance has it: AWS charges for all public IPv4 addresses ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)) |
| Follows the subnet, so the same code gets none in a subnet that assigns none | A reader of the instance block does not see that it has one; the output `public_ip` shows it |
| No fixed address to manage | It is released at a stop or a termination and cannot be had again ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)) |

**When to change:** When the instance moves to a private subnet (decision 1), or when a fixed address is needed. AWS recommends an Elastic IP address for one that has to persist ([Amazon EC2 instance IP addressing](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/using-instance-addressing.html)).

---

## 7. `t3.micro`, and the CPU Credits Left to the Default

**Decision:** `variables.tf` sets `instance_type` to `t3.micro` by default. `main.tf` has no `credit_specification`.

**Rationale:**
- The instance does a few seconds of work at its first boot. A small burstable type is enough, and a variable lets a reader choose another x86_64 type.
- T3 instances launch in unlimited mode by default ([Unlimited mode concepts for burstable performance instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-unlimited-mode-concepts.html)). In deployment-01 the option read back as `unlimited` (evidence section 2, block I6).
- In that mode an instance can go above its baseline and pay for it. If its average over 24 hours stays at or below the baseline, there is no additional charge ([Unlimited mode concepts for burstable performance instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-unlimited-mode-concepts.html)). For a short script that is the likely case, and for a program that never rests it is not.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The CPU is not slowed down when the credits are used up | A process that runs wild costs extra money |
| One variable to change the size | A change of the type stops and starts the instance ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)), and its public address changes with that ([Troubleshoot changing the instance type](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/troubleshoot-change-instance-type.html)) |
| Nothing about credits to maintain | The mode can differ by account, because the default can be set per account and Region ([Unlimited mode concepts for burstable performance instances](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/burstable-performance-instances-unlimited-mode-concepts.html)) |

**When to change:** For an instance that stays up. Set `credit_specification` to `standard` where the cost must have a ceiling, or choose a type that is not burstable where the CPU is busy all day.

---

## 8. A Startup Script That Reports by the Console

**Decision:** `main.tf` gives the instance a `user_data` script that makes two requests and writes one line, with the label `EC2-STARTUP-CHECK`, to the console.

**Rationale:**
- A running instance is not yet a working one. The line shows that the system started, that it reached the internet over HTTPS, and that its metadata service refuses a request without a token (evidence section 3, block B2).
- It needs no login, no open port and no permission on the instance, so it fits decision 2.
- The line holds status codes only: no address, no account ID and no secret. The console output around it can hold private addresses, so the check keeps only the text from the label on.
- The script asks up to 30 times, because the network may not be ready at once. In deployment-01 the first attempt was answered (evidence section 3, block B2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Proof from inside without a way in | One look at the first boot, and no monitoring afterwards |
| The script is part of the reviewed code | On Linux it runs only at the first launch ([Run commands when you launch an EC2 instance with user data input](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/user-data.html)). A changed script stops and starts the instance by default ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)) and still does not run again |

**When to change:** When the script starts to install software. Then set `user_data_replace_on_change`, so that a changed script gives a new instance ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)), or build an image that already holds the software.

---

## 9. Names and Tags from One Variable

**Decision:** `variables.tf` declares `project_name`. `main.tf` builds the names from it, and `provider.tf` sets the tags `Project`, `Tier` and `ManagedBy` once in `default_tags`.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. The provider applies it to the root volume too ([aws_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/instance)), which no line of `main.tf` tags.
- One variable gives the name of the group, both `Name` tags and the `Project` tag, so they cannot differ.
- In deployment-01 the instance and the group carried four tags and the root volume three (evidence section 2, block I5). The cleanup searched the instances and volumes of the Region by the `Project` tag (evidence section 4, block CLEANUP).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One place to change a common tag | A reader must look in `provider.tf` to see all the tags of the instance |
| A leftover is found by its tag | A new project name gives the group a new name, and a new name makes Terraform replace the group ([aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)) |

**When to change:** When a second copy of this project runs in the same VPC. Give it another `project_name`: two groups of one name cannot exist in one VPC ([Error codes for the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/APIReference/errors-overview.html)).

---

## 10. Local State, No Backend

**Decision:** The `terraform` block in `versions.tf` declares no backend, and no other file does. State is the file `terraform.tfstate` in this folder and is never committed.

**Rationale:**
- One person applies and destroys this project in one sitting.
- A remote backend needs resources of its own, which would have to exist before this project and outlive it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs on the local file system ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| No extra resources to clean up | Local state is a plaintext file and is to be treated as sensitive ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). This one holds the public address of the instance |

**Production mitigations:**
1. A remote backend with locking and encryption at rest. The S3 backend locks with `use_lockfile`, and HashiCorp points to Bucket Versioning for its bucket ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)).
2. State access limited to the people and pipelines that run Terraform.

---

## 11. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file `.terraform.lock.hcl` is committed and holds the exact provider version, 5.100.0.

**Rationale:**
- The dependency lock file records the versions Terraform selected, so that it makes the same decisions again, and HashiCorp says to include it in version control ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)).
- `~>` lets only the last named part of a version increase ([Version constraints](https://developer.hashicorp.com/terraform/language/expressions/version-constraints)), so `~> 5.0` stays within major version 5, and an upgrade beyond it is a decision and not an accident.
- Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | Moving to a newer provider is a deliberate step: `terraform init -upgrade`, then a review of the plan |
| A clear floor for the Terraform version | The AWS provider is held to major version 5 |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.
