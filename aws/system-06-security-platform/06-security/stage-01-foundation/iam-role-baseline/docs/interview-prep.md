# Interview Questions: IAM Role Baseline

DevOps-level interview questions on IAM roles, trust policies and permissions policies, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/iam-role-baseline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational IAM Concepts

**Q1. What is an IAM role, and how does it differ from an IAM user?**

A role is an IAM identity with permission policies, like a user, but it is not tied to one person: it is meant to be assumed by whoever needs it. It has no password and no access keys. Assuming it gives temporary security credentials for a role session ([IAM roles](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles.html)). This project declares one role, `ec2-baseline-role`, in `main.tf`, and no user at all.

| | IAM user | IAM role |
|---|---|---|
| Belongs to | One person or application | Whoever is allowed to assume it |
| Credentials | Long-term: password, access keys | Temporary, for a session |
| In this project | None | `aws_iam_role.ec2_role` |

---

**Q2. A role has two kinds of policy. What are they, and where is each in this code?**

The trust policy says who may assume the role. It is a resource-based policy attached to the role, which makes a role both an identity and a resource ([Policies and permissions in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies.html)). The permissions policy says what the role may do once assumed. In `main.tf` the trust policy is the `assume_role_policy` argument of the role, and the permissions policy is the separate resource `aws_iam_policy.ec2_read_policy`, joined to the role by the attachment.

| | Trust policy | Permissions policy |
|---|---|---|
| Answers | Who may assume the role | What the role may do |
| Has a principal | Yes | No |
| In this project | Service `ec2.amazonaws.com`, action `sts:AssumeRole` | `ec2:Describe*` on `*` |
| Evidence | Section 2, block I1 | Section 2, block I2 |

---

**Q3. What is the principal in this role's trust policy?**

A service principal: `ec2.amazonaws.com`. A service role is an IAM role that a service assumes to perform actions on your behalf ([IAM roles](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles.html)). The deployed trust policy had one statement and one principal, and no account, no user and no wildcard (evidence section 2, block I1). That is the whole trust of this role: no person and no other account can assume it.

---

**Q4. The provider has a region, but is the role created in a region?**

No. IAM is available globally, and the resources of a global service are not specific to a Region ([Resilience in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/disaster-recovery-resiliency.html), [Global services](https://docs.aws.amazon.com/whitepapers/latest/aws-fault-isolation-boundaries/global-services.html)). The variable `aws_region` in `variables.tf` only configures the provider. The evidence shows it: the ARNs of the role and the policy have an empty region field (evidence section 1, block OUTPUTS). In practice this means the names must be unique in the account, not in a region, and the cleanup looks at the account as a whole.

---

**Q5. What does this project cost to run?**

Nothing. IAM is offered at no additional charge ([AWS IAM FAQs](https://aws.amazon.com/iam/faqs/)), and the code creates only a role, a policy and an attachment (`main.tf`). The reason to destroy it in the same sitting is not cost: a role that nobody maintains is an identity nobody watches (`docs/setup-guide.md`, step 10).

---

## Roles, Trust and Amazon EC2

**Q6. How does an application on an EC2 instance get credentials from a role?**

Not from the role directly. An application on an instance is separated from AWS by the operating system, so one more step is needed: an instance profile attached to the instance ([Use an IAM role to grant permissions to applications running on Amazon EC2 instances](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-ec2.html)). The instance profile holds the role, Amazon EC2 assumes the role through it, and the application receives temporary credentials. This project stops one step before that: it builds the role and its permissions and no instance profile (`docs/design-decisions.md`, decision 10).

**From the Role to an Application**

```mermaid
flowchart LR
    A["Role with trust for ec2.amazonaws.com"] --> B["Instance profile holding the role"]
    B --> C["Instance launched with the profile"]
    C --> D["Application gets temporary credentials"]
    A -.- E["This project ends here"]
```

---

**Q7. What is an instance profile, and why does this role have none?**

An instance profile is a container for a role that can be attached to an instance at launch, and it can hold only one role ([Create a role to delegate permissions to an AWS service](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_create_for-service.html)). The console creates one with the role's name when a role for Amazon EC2 is created there; through the CLI or the API the role and the profile are separate actions ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)). Terraform uses the API, and `main.tf` declares no `aws_iam_instance_profile`. The deployment confirmed it: the role was in no instance profile (evidence section 2, block I5). The cleanup still looks for a profile of the role's name, in case someone had made one by hand (evidence section 4, block CLEANUP).

---

**Q8. Who can assume this role, and how do you know?**

Only the Amazon EC2 service. I know it from the deployed trust policy and not from the code alone: one statement, effect `Allow`, action `sts:AssumeRole`, principal the service `ec2.amazonaws.com` (evidence section 2, block I1). The check that produced that block fails if the policy has a second statement or any other principal. Before the apply, the saved plan was read the same way, so that no role with a wider trust could be created (`docs/setup-guide.md`, step 5).

---

**Q9. What is `iam:PassRole`, and does this project need it?**

To configure a service with a role, the caller passes the role to the service, and for that the caller needs the `iam:PassRole` permission ([Grant a user permissions to pass a role to an AWS service](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_passrole.html)). Granting it on `*` would allow passing any role to an instance, so least privilege is to name the role's ARN ([Grant permissions to attach an IAM role to an instance](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/permission-to-pass-iam-roles.html)). This project creates the role and passes it to nothing, so the apply does not need it. Whoever later launches an instance with the role does (`docs/troubleshooting.md`, section 2).

---

**Q10. What has to be removed before a role can be deleted, and how does this project handle it?**

When a role is deleted through the API, its inline policies, its attached managed policies and its instance profiles must be removed first, or the deletion fails ([DeleteRole](https://docs.aws.amazon.com/IAM/latest/APIReference/API_DeleteRole.html)). Here the attachment is a resource of its own in `main.tf`, so the destroy removes it with the rest: three resources were destroyed, the same three the state listed after the apply (evidence section 4, block DESTROY). What Terraform cannot remove is anything added by hand, because it is not in the state (`docs/troubleshooting.md`, section 6).

---

## Policies and Policy Evaluation

**Q11. What kinds of identity-based policy are there, and which does this project use?**

Three: AWS managed, customer managed and inline ([Managed policies and inline policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-vs-inline.html)). This project creates a customer managed policy and attaches it. The deployment showed one attached policy on the role and no inline policy (evidence section 2, block I3).

| | AWS managed | Customer managed | Inline |
|---|---|---|---|
| Managed by | AWS | You | You |
| Can be changed by you | No | Yes | Yes |
| Applies to | Many principals | Many principals | One identity |
| In this project | Not used | `ec2-read-only-policy` | Not used |

The reasons are in `docs/design-decisions.md`, decision 3.

---

**Q12. The evidence shows the policy at version `v1`. What are policy versions?**

A change to a customer managed policy does not overwrite it: IAM creates a new version, keeps up to five, and one of them is the default that is in force ([Versioning IAM policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-versioning.html)). The deployment read the policy's default version as `v1`, marked as default, and then read the document of that version (evidence section 2, block I2). Reading the default version and not just "the policy" matters in an account where someone may have added a version by hand.

---

**Q13. How does AWS decide whether a request is allowed?**

Every request starts as denied; that is the implicit deny. A policy must explicitly allow the action, and an explicit deny in any policy overrides an allow ([How AWS enforcement code logic evaluates requests](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_policy-eval-denyallow.html)). This role has one allow statement and no deny (`main.tf`). So a describe action is allowed, and everything else falls through to the implicit deny, which is what the two behavior checks returned (evidence section 3, blocks B1 and B2).

**Evaluation of a Request Made with This Role**

```mermaid
flowchart TD
    A["Request"] --> B{"Explicit Deny in a policy?"}
    B -->|"Yes: none in this project"| X["Denied: explicit deny"]
    B -->|No| C{"Allow statement matches?"}
    C -->|"Yes: ec2:Describe*"| D["Allowed"]
    C -->|"No: any other action"| E["Denied: implicit deny"]
```

---

**Q14. Why does the check for the denied actions insist on `implicitDeny` and not just on "denied"?**

Because the two mean different things. An explicit denial comes from a Deny statement; an implicit denial means there is no applicable Deny and no applicable Allow ([The difference between explicit and implicit denies](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_AccessPolicyLanguage_Interplay.html)). This project declares no Deny (`main.tf`). An `explicitDeny` in the result would therefore point to a policy the project does not know about, such as a guardrail of an organization, and the check is written to fail on it. All four actions came back `implicitDeny` (evidence section 3, block B2).

---

**Q15. The policy uses `"Resource": "*"`. Is that not the opposite of least privilege?**

Not for these actions. The describe actions of Amazon EC2 do not support resource-level permissions ([Identity-based policies for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-policies-for-amazon-ec2.html)), and a statement for such an action must use the wildcard in its resource element ([Troubleshoot IAM policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot_policies.html)). A narrower resource would not make the policy safer; it would make it stop working. The real limit of this policy is its action list. `docs/design-decisions.md`, decisions 4 and 5, record the two wildcards, each with its reason.

---

**Q16. What does `ec2:Describe*` cover, and what is the risk of the wildcard in the action?**

Every Amazon EC2 action whose name begins with Describe. It is the pattern of AWS's own read-only example for the EC2 API ([Example policies to control access the Amazon EC2 API](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ExamplePolicies_EC2.html)). The risks are two. The pattern also covers describe actions that are added later, without anyone reviewing them. And read-only is not harmless: the role can see instances, networks and security groups of the whole account. The deployment proved the boundary on the other side: starting and terminating instances were denied (evidence section 3, block B2). `docs/design-decisions.md`, decision 4.

---

**Q17. Which IAM quotas matter for a role like this?**

By default an account can hold 1000 roles and 1500 customer managed policies, a role can have 20 managed policies attached, and a trust policy can be 2048 characters long ([IAM and AWS STS quotas](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_iam-quotas.html)). This project uses one role, one policy and one attachment (`main.tf`), far from any of them. They matter when a platform creates a role per workload: then the count of roles and policies is watched with `aws iam get-account-summary` (`docs/troubleshooting.md`, section 3).

---

## Terraform Patterns

**Q18. How is the configuration split across files?**

| File | Holds |
|---|---|
| `main.tf` | The role with its trust policy, the policy with its document, the attachment |
| `variables.tf` | Four typed variables, each with a description and a default |
| `outputs.tf` | Three outputs |
| `provider.tf` | The provider, its region and the default tags |
| `versions.tf` | The Terraform and provider constraints |

Each file has one job. The three resources stay together in `main.tf` because they only make sense together (`docs/design-decisions.md`, decision 1).

---

**Q19. How does Terraform know to create the attachment after the role and the policy?**

From the references. In `main.tf` the attachment's `role` is `aws_iam_role.ec2_role.name` and its `policy_arn` is `aws_iam_policy.ec2_read_policy.arn`, so both must exist before it. No `depends_on` is written: that meta-argument is for a dependency the arguments do not show ([meta-arguments](https://developer.hashicorp.com/terraform/language/meta-arguments)), and here they show it. The role and the policy do not refer to each other.

**Dependency Graph of the Three Resources**

```mermaid
graph TD
    R["aws_iam_role.ec2_role"] --> A["aws_iam_role_policy_attachment.attach_policy"]
    P["aws_iam_policy.ec2_read_policy"] --> A
```

---

**Q20. Why are the two policy documents written with `jsonencode` in `main.tf`?**

So that each document sits beside the resource it belongs to and is reviewed with it. The trust policy is the most security-relevant text of the project, and a reviewer of the role should not have to open a second file to see who may assume it. The cost is reuse: another role cannot share the document without copying it. When several roles need one trust policy, or the policy needs conditions, the `aws_iam_policy_document` data source is the better tool (`docs/design-decisions.md`, decision 2).

---

**Q21. What is the difference between `aws_iam_role_policy_attachment` and `aws_iam_role_policy`?**

The first attaches a managed policy, which exists by itself, to a role. The second writes an inline policy into the role. That is the difference between a managed and an inline policy: a managed policy can apply to many principals, an inline policy belongs to a single identity ([Managed policies and inline policies](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_managed-vs-inline.html)). This code uses the attachment, so the role has one attached policy and no inline one (evidence section 2, block I3). `docs/design-decisions.md`, decision 3.

---

**Q22. Why apply a saved plan, and what did the review of the plan look at here?**

`terraform plan -out` writes the plan to a file and `terraform apply <file>` applies exactly that, so what was reviewed is what is created ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)). For an identity project the review is an access review, not a count: who may assume the role, what the policy allows, and whether each wildcard is explained. The apply then created the three resources of the plan and nothing else (evidence section 1, block APPLY). Two things can go wrong with a saved plan. It can hold sensitive values, so it is never committed. And it goes out of date when the state is written after it was made (`docs/troubleshooting.md`, section 7).

**Saved Plan Workflow of This Build**

```mermaid
flowchart LR
    A["terraform plan -out"] --> B["Access review: trust, permissions, wildcards"]
    B --> C{"Approved?"}
    C -->|Yes| D["terraform apply of the saved file"]
    C -->|No| E["Change the code and plan again"]
    E --> A
```

---

**Q23. What do `versions.tf` and the lock file each do?**

`versions.tf` states what is acceptable: Terraform `>= 1.5.0` and the AWS provider `~> 5.0`, which holds the provider to major version 5 ([Manage Terraform versions](https://developer.hashicorp.com/terraform/tutorials/configuration-language/versions)). The dependency lock file records what was actually selected, with checksums, so that the next `terraform init` makes the same selection ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). The setup guide runs `terraform init -lockfile=readonly`, which does not change the lock file ([terraform init](https://developer.hashicorp.com/terraform/cli/commands/init)). The deployment ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS). `docs/design-decisions.md`, decision 9.

---

**Q24. How are tags applied, and what did the deployed resources carry?**

Three tags are set once in `default_tags` in `provider.tf`: `Project`, `Tier` and `ManagedBy`. The role and the policy each add their own `Name` in `main.tf`. A tag set on a resource overrides a default tag of the same name ([Configure default tags for AWS resources](https://developer.hashicorp.com/terraform/tutorials/aws/aws-default-tags)). IAM roles and customer managed policies can both be tagged ([Tags for IAM resources](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_tags.html)), and the deployment showed the same four tags on each, with `Name` equal to the IAM name (evidence section 2, block I4). The tags were added during this build; before it the code set none (`docs/troubleshooting.md`, Issues Faced During Implementation). `docs/design-decisions.md`, decision 7.

---

## Security

**Q25. How does this project apply least privilege, and where does it fall short?**

AWS's guidance is to grant only the permissions a task needs, and to have workloads use temporary credentials through roles ([Security best practices in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html)). Three things here follow it. The trust is one service principal (evidence section 2, block I1). The permissions are read-only for one service, and everything else is denied (evidence section 3, block B2). And a role, not a user with access keys, is what a workload would use. It falls short in one place: `ec2:Describe*` is a pattern and not the list of actions a known workload calls. A baseline has no workload yet, and `docs/design-decisions.md`, decision 4, says when to narrow it.

---

**Q26. How did you prove what the role can do without anything assuming it?**

With the IAM policy simulator. It evaluates the role's policies for a list of actions and returns a decision for each, without sending a real request to any service ([IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)). Two describe actions came back `allowed`; two EC2 write actions and one action each of Amazon S3 and IAM came back `implicitDeny` (evidence section 3, blocks B1 and B2). I say what this is and is not. It is a simulation of the policies, and AWS notes its results can differ from the live environment ([SimulatePrincipalPolicy](https://docs.aws.amazon.com/IAM/latest/APIReference/API_SimulatePrincipalPolicy.html)). It is not a call made by an instance: the role has no instance profile, so there is no such call to make. The evidence file says so in its header.

---

**Q27. What is a permissions boundary, and should this role have one?**

A permissions boundary sets the maximum permissions an identity can have, and AWS recommends it for delegating permissions management inside an account ([Security best practices in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/best-practices.html)). This role has none: `main.tf` sets no `permissions_boundary` (`docs/design-decisions.md`, decision 10). For a role whose one policy is read-only and is changed only through this repository, a boundary would add little. It becomes important when other people may attach policies to the role: then the boundary caps what any of those policies can grant.

---

**Q28. How do you keep sensitive values out of a public repository in a project like this?**

Three layers. Files: state, saved plans and variable files are ignored by git; Terraform's style guide says the state file can contain secrets and belongs in `.gitignore` ([Style Guide](https://developer.hashicorp.com/terraform/language/style)). Evidence: the account ID is replaced by the placeholder `<AWS_ACCOUNT_ID>`, also inside each ARN, so the file still shows which ARN is which; the names of the role and the policy are the code's own and stay. Review: a second, independent pass searched the masked file for the real value before it was written, and a person read the summary of what was masked. The header of the evidence file states what was masked and what was not.

---

## Production Readiness

**Q29. What would you change before a real workload uses this role?**

In the order of what matters first:

- **An instance profile** that holds the role, declared in the code so that the destroy removes it.
- **The actions the workload calls**, in place of the pattern `ec2:Describe*`.
- **`iam:PassRole` for this one role** on whoever launches the instances.
- **A permissions boundary**, if anyone but this repository may change the role.
- **Remote state** with locking.

None of these is in the code today. `docs/design-decisions.md` says so in decisions 4, 8 and 10.

---

**Q30. This project keeps state locally. Why, and what is the production answer?**

Local state fits one person applying and destroying in one sitting, and a remote backend would need resources of its own that exist before the project and outlive it. The local backend keeps state in a file on disk and locks it with system APIs, which protects one machine and not a team ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)). For shared use the answer is a remote backend with locking and encryption, for example Amazon S3 with its `use_lockfile` argument ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)). For an IAM project there is one more reason: the state holds the account ID and both policy documents. `docs/design-decisions.md`, decision 8.

---

**Q31. How would you run this for dev, staging and production?**

One copy of the code, one state per environment, and the differences in variables. `variables.tf` already carries what differs: the two names and `project_name`, which becomes the `Project` tag. Because IAM names are unique in an account and not in a region (Q4), environments that share an account need the environment in the names, or the second apply fails on a name that exists (`docs/design-decisions.md`, decision 6). With one account per environment the default names can stay. As a module the folder keeps its three resources, four variables and three outputs; the provider block moves to the caller, and with it the default tags.

---

## DevOps and Platform Engineering

**Q32. "The apply succeeded" and "it works" are different claims. How did you separate them here?**

By three kinds of evidence, each named for what it proves. The apply's summary proves resources were created: 3 added, with the three addresses read from the state (evidence section 1). Inspection proves what they are: the trust policy, the policy document, the attachment, the tags, the missing instance profile (section 2, I1 to I5). Behavior proves what the role can and cannot do (section 3, B1 and B2). The cleanup after the destroy is a fourth kind, and the file has exactly those four sections.

**Evidence of One Deployment**

```mermaid
flowchart LR
    A["Apply: 3 added"] --> B["Inspection: I1 to I5"]
    B --> C["Behavior: B1, B2"]
    C --> D["Destroy: 3 destroyed"]
    D --> E["Cleanup: role, policy, versions, instance profile absent"]
```

---

**Q33. How do you know the destroy really removed everything?**

Not from "Destroy complete" and not from an empty state alone. After the destroy, four read-only checks ran against the account itself: the role by name, the policy by name among the customer managed policies, the versions of the policy, and an instance profile of the role's name. All four were absent at the first read and the state listed no resource (evidence section 4, block CLEANUP). The instance profile is on the list although the code creates none, because the console creates one of the same name for an EC2 role made there ([Use instance profiles](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-ec2_instance-profiles.html)), and a leftover would not be in the state.

---

**Q34. How would you put a change to this role into a pipeline?**

The stages already exist as steps; a pipeline would run them in the same order.

1. `terraform fmt -check` and `terraform validate` on every change.
2. Plan with `-out` and `-input=false`, the plan file as the artifact ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)).
3. An access review of the plan by a person: every principal of the trust policy, every action and every wildcard.
4. Apply of that saved file.
5. Inspection and policy simulation as a stage of their own, their output kept as a masked artifact. The pipeline fails if an action outside the intended list comes back allowed.

**Pipeline for a Change to the Role**

```mermaid
flowchart TD
    A["fmt and validate"] --> B["plan -out"]
    B --> C{"Access review approved?"}
    C -->|Approved| D["apply the saved plan"]
    C -->|Rejected| X["Stop"]
    D --> E["Inspection and policy simulation"]
    E --> F{"Only the intended actions allowed?"}
    F -->|Yes| G["Pass"]
    F -->|No| H["Fail and alert"]
```
