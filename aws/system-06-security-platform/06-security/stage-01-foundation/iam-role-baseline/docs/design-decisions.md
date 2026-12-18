# Design Decisions: IAM Role Baseline

This document records the key design decisions made during the implementation of the IAM Role Baseline module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. Single-File Resource Strategy (`main.tf`)

**Decision:** All three resources, the role, the policy and the attachment, are declared in `main.tf`.

**Rationale:**
- Three resources that only make sense together are read fastest in one place: the trust policy, the permissions and the link between them fit on one screen.
- The other files keep their single jobs: `variables.tf`, `outputs.tf`, `provider.tf` and `versions.tf`.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The whole identity is reviewed in one file | A larger set of roles would make the file long |
| No jumping between files to follow one reference | No natural place for a second, unrelated role |

**When to change:** When the folder declares more than one role. Then give each role and its policies a file of their own, or a module.

---

## 2. Trust Policy Written Inline with `jsonencode`

**Decision:** The trust policy of the role is written in `main.tf` with `jsonencode`, and it trusts one principal only: the service `ec2.amazonaws.com`.

**Rationale:**
- A role's trust policy is the resource-based policy that says who may assume the role ([Policies and permissions in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies.html)). It is the most security-relevant line of this project, so it sits beside the role it belongs to and is reviewed with it.
- One statement with one service principal is the narrowest trust this role can have. The deployment showed exactly that statement (evidence section 2, block I1).
- Written as an HCL object in the same file, the document needs no separate JSON file that would have to be kept in step with the role.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The trust is visible where the role is declared | A long trust policy would crowd `main.tf` |
| No second file to keep in step | The document cannot be reused by another role without copying it |

**When to change:** When several roles share one trust policy, or when the policy needs conditions. Then build it once with the `aws_iam_policy_document` data source and refer to it.

---

## 3. Customer Managed Policy, Not an AWS Managed or Inline Policy

**Decision:** `main.tf` creates a customer managed policy with `aws_iam_policy` and attaches it with `aws_iam_role_policy_attachment`.

**Rationale:**
- The project owns the exact permissions. AWS says its managed policies do not grant least-privilege permissions ([AWS managed policies for job functions](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_job-functions.html)). It also says it is generally better to use customer managed policies than inline policies or AWS managed policies ([Edit IAM policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_manage-edit.html)).
- A managed policy is an entity of its own with an ARN, so it can be attached to another role later and inspected by itself. The deployment read it that way (evidence section 2, block I2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The permissions are in this repository and change only by a commit | The project must maintain the policy; AWS does not update it |
| One policy can serve several roles | One more resource and one attachment to create and to clean up |

**Comparison: the three kinds of identity-based policy:**

| | Customer managed (this code) | AWS managed | Inline | Source |
|---|---|---|---|---|
| Who manages it | You | AWS | You | [Managed policies and inline policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-vs-inline.html) |
| Can its permissions be changed | Yes | No | Yes | [Managed policies and inline policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-vs-inline.html) |
| How many principals it applies to | Many | Many | One: it belongs to a single identity | [Managed policies and inline policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-vs-inline.html) |
| Versions kept | Up to five | Kept by AWS | None: inline policies are not versioned | [Versioning IAM policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-versioning.html) |
| In this project | `aws_iam_policy.ec2_read_policy` | Not used | Not used: the role had no inline policy | `main.tf`; evidence section 2, block I3 |

**When to change:** When a permission must never be attached to anything but this one role. Then an inline policy, `aws_iam_role_policy`, ties it to the role's lifetime.

---

## 4. Read-Only Scope (`ec2:Describe*`) as the Baseline Permission Set

**Decision:** The policy in `main.tf` allows one action pattern, `ec2:Describe*`, and nothing else.

**Rationale:**
- A baseline role should be able to look and not to change. AWS's own read-only example for the Amazon EC2 API grants exactly this pattern ([Example policies to control access the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ExamplePolicies_EC2.html)).
- The deployment proved both halves by policy simulation: two describe actions were allowed, and starting or terminating an instance, listing S3 buckets and creating an IAM user were each denied by implicit deny (evidence section 3, blocks B1 and B2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One line covers every current describe action | The wildcard also covers describe actions AWS adds later, without a review |
| No write, no access to another service | Describe actions reveal the layout of the account: instances, networks, security groups |

**When to change:** When the workload is known. Then replace the pattern by the describe actions it calls.

---

## 5. Wildcard Resource Scope for the Read-Only Policy

**Decision:** The policy in `main.tf` sets the resource to `"*"`.

**Rationale:**
- The describe actions of Amazon EC2 do not support resource-level permissions, so a statement that grants them cannot name single resources ([Identity-based policies for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-policies-for-amazon-ec2.html)).
- For an action without resource-level permissions the resource element must be the wildcard ([Troubleshoot IAM policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot_policies.html)). The wildcard here is what the service requires, not a shortcut.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The policy works: a narrower resource would not grant the describe actions | The role can describe every EC2 resource of the account, in every region |
| One statement, no list of ARNs to maintain | Access cannot be limited to one environment by resource |

**When to change:** Only together with decision 4. Any action added that does support resource-level permissions goes into a statement of its own with its resources named.

---

## 6. Role and Policy Names as Input Variables

**Decision:** The names are the variables `role_name` and `policy_name` in `variables.tf`, with the defaults `ec2-baseline-role` and `ec2-read-only-policy`.

**Rationale:**
- The same code can be applied under another name without editing `main.tf`.
- Fixed names, not generated ones, make the role easy to find and to check: the cleanup looks for these two names (evidence section 4, block CLEANUP).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A reader sees the names in the plan and in the console | A second apply of the same code in the same account needs other names, or it fails on a name that exists |
| Checks and documents can name the resources | The names carry no environment unless the caller adds one |

**When to change:** When the code runs for several environments in one account. Then put the environment in the names, or use `name_prefix`.

---

## 7. Tags Through the Provider's Default Tags

**Decision:** `Project`, `Tier` and `ManagedBy` are set once, in `default_tags` in `provider.tf`. The role and the policy each set only their own `Name` in `main.tf`.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. A tag set on a resource overrides a default tag of the same name ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)).
- IAM roles and customer managed policies can both be tagged ([Tags for IAM resources](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_tags.html)). The deployment showed the same four tags on each (evidence section 2, block I4).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One place to change a common tag | A reader must look in `provider.tf` to see all the tags of a resource |
| The role and the policy are found by one tag | The attachment has no tags (`main.tf`) and is not found by it |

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
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs, which protects one machine and not a team ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| No extra resources to clean up | State holds the account ID and the policy documents in plain text. It must be kept out of git and backed up somewhere private |

**Production mitigations:**
1. A remote backend with locking and encryption at rest.
2. State access limited to the people and pipelines that run Terraform.

---

## 9. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file is committed and holds the exact provider version.

**Rationale:**
- The dependency lock file records the provider version that was selected, with checksums, so that the next `terraform init` makes the same selection ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). The deployment ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).
- `~> 5.0` holds the provider to major version 5 ([Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions)), so an upgrade to a new major version is a decision and not an accident.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | Moving to a newer provider is a deliberate step: `terraform init -upgrade`, then a review of the plan |
| A clear floor for the Terraform version | The AWS provider is held to major version 5 |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.

---

## 10. What This Baseline Leaves Out

**Decision:** `main.tf` declares no instance profile, no permissions boundary, no condition in either policy and no path other than the default.

**Rationale:**
- An instance receives a role through an instance profile, and a role created through the API has none until one is created as a separate action ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)). Leaving it out keeps the project to the identity itself. The deployment confirmed the role was in no instance profile (evidence section 2, block I5).
- Each of the other three is a subject of its own and would add policy text this outcome does not need.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A small project that can be read in one sitting | No instance can use the role as it stands |
| Nothing to clean up beyond three resources | The behavior of the role is proven by policy simulation, not by a live call from an instance |

**Recommended next step:** Before a workload uses this role, add an `aws_iam_instance_profile` that holds it, replace the action pattern by the actions the workload calls (decision 4), and set a permissions boundary if other people may change the role.
