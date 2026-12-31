# Interview Questions: Secrets Manager Integration

DevOps-level interview questions on AWS Secrets Manager, on keeping passwords out of Terraform's files and on giving one workload the right to read one secret, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/secrets-manager-integration-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational Secrets Concepts

**Q1. What does AWS Secrets Manager do, and what does this project create?**

It keeps a password or another secret encrypted, hands it out over an API to whoever has the permission, and can change it on a schedule. This project creates one secret with a user name and a generated password, and an IAM role for Amazon EC2 that may read it: six resources in `main.tf`. A test fixture of two more proved that the read works (evidence section 1, block APPLY) and is off by default (`docs/design-decisions.md`, decision 8).

---

**Q2. Why not put the password into a configuration file or an environment variable?**

Because then every copy of the file is a copy of the password, nobody can say who read it, and changing it means finding all copies. With a secrets service there is one place, a permission in front of it, and an entry in AWS CloudTrail for every read ([GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html)). The application holds a name and a role, and neither is a secret. The same thought applies to Terraform itself, which likes to write down everything it is given (`docs/design-decisions.md`, decision 1).

---

**Q3. What is a secret made of?**

Metadata and versions. The metadata is the name, the description, the tags, the key, the resource policy and the rotation settings; the versions hold the encrypted value ([What's in a Secrets Manager secret?](https://docs.aws.amazon.com/secretsmanager/latest/userguide/whats-in-a-secret.html)). Only the value is encrypted, not the name, the description or the tags ([Secret encryption and decryption in AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/security-encryption.html)). So nothing confidential belongs into a name. In this project the description says "Database credentials", and that is as much as it should say (`main.tf`).

---

**Q4. What are `AWSCURRENT`, `AWSPREVIOUS` and `AWSPENDING`?**

Labels that point at versions. `AWSCURRENT` is the version a reader gets when it names none, `AWSPREVIOUS` the one before, and `AWSPENDING` one that is being prepared during a rotation ([What's in a Secrets Manager secret?](https://docs.aws.amazon.com/secretsmanager/latest/userguide/whats-in-a-secret.html)). When a new value is stored, the first label moves to it and the second to the version it left ([PutSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_PutSecretValue.html)). That is why an application should ask for the secret by name and not for a version ID. In deployment-01 there was one version, with the one label `AWSCURRENT` (evidence section 2, block I2).

**A New Value Moves the Labels**

```mermaid
flowchart LR
    subgraph Before
        A1[Version A: AWSCURRENT]
    end
    subgraph After
        A2[Version A: AWSPREVIOUS]
        B2[Version B: AWSCURRENT]
    end
    Before -->|a new value is stored| After
```

---

**Q5. Secrets Manager or Parameter Store?**

Both keep a value encrypted with a KMS key. AWS recommends Secrets Manager for credentials, because it brings automatic rotation and replication to other Regions, and points to Parameter Store for configuration ([AWS Systems Manager Parameter Store](https://docs.aws.amazon.com/systems-manager/latest/userguide/systems-manager-parameter-store.html)). This project stores a database credential, so it uses Secrets Manager, and it uses neither of the two extras yet (`docs/design-decisions.md`, decision 5). Said openly in an interview: without rotation the difference today is small, and the choice is made for what comes next.

---

**Q6. What does this project cost, and what drives the price of secrets in general?**

A price for each secret and month, and one for each 10,000 requests. The rates the deployment was planned with, and their source, are in `docs/setup-guide.md`, step 10. In the test the instance and its public address cost many times more than the secret. In a real system it is the other way: hundreds of secrets, and applications that ask for the value on every request. The answer to the second is a cache in the client, which AWS recommends for speed and cost ([GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html)).

---

## The Secret and Its Password

**Q7. Where does the password of this project exist, and where does it not?**

In AWS Secrets Manager, encrypted, and for a moment in the memory of Terraform while it runs. Not in the code, not in the saved plan, not in the state, not in an output and not in the evidence. The deployment checked the plan, the state and the state after a refresh field by field (evidence section 2, block I6), and no command printed the value. One read is easy to forget: the AWS provider fetches the value itself when Terraform refreshes the version, and stores nothing of the answer ([secret_version.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/secretsmanager/secret_version.go)).

**The Way of the Password**

```mermaid
flowchart LR
    R[random provider] -->|in memory| T[Terraform run]
    T -->|write-only argument| S[(AWS Secrets Manager)]
    S -->|GetSecretValue| I[Instance with the role]
    T -.->|never| P[Plan file]
    T -.->|never| F[State file]
```

---

**Q8. What is an ephemeral resource in Terraform?**

One that exists during a single operation. Terraform opens it when something needs its result, closes it afterwards, and stores nothing about it in the state or the plan ([ephemeral block reference](https://developer.hashicorp.com/terraform/language/block/ephemeral)). `ephemeral "random_password"` in `main.tf` is the example: it generates 20 characters, hands them on, and is gone. Its price is that it may be used only in places that do not store it either (`docs/troubleshooting.md`, section 3).

---

**Q9. What is a write-only argument, and why is `sensitive = true` not enough?**

A write-only argument is passed to the provider and then forgotten: Terraform does not store its value ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)). `sensitive` does something else. It hides a value on the screen, and the value still stands in the state and in the plan ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). The first is about storage, the second about display.

| | On the screen | In the state and plan |
|---|---|---|
| Ordinary argument | Shown | Stored |
| `sensitive = true` | Hidden | Stored |
| Write-only argument | Hidden | Not stored |

The rows are the behavior the two pages describe; `main.tf` uses the third (`docs/design-decisions.md`, decision 1).

---

**Q10. A new password is generated in every plan. Why does the secret not change every time?**

Because Terraform is told when to write. It cannot compare a value it does not store, so it watches the number `secret_string_wo_version` beside it and writes the value only when that number changes ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)). A plan after the apply of deployment-01 said "No changes", although it had generated another password in between (evidence section 2, block I6). To set a new password, raise the number in `main.tf` (`docs/design-decisions.md`, decision 2).

---

**Q11. You need the password because a database has to be created with it. How does that work without storing it?**

The same way once more. An ephemeral block reads the secret during the run, and the database resource takes the value through a write-only argument of its own. HashiCorp shows exactly this pair for Amazon RDS ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)).

```hcl
ephemeral "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret_version.db_credentials.secret_id
}

resource "aws_db_instance" "main" {
  password_wo         = jsondecode(ephemeral.aws_secretsmanager_secret_version.db.secret_string)["password"]
  password_wo_version = 1
}
```

This is an example with the other arguments left out; `main.tf` has no database. The secret is a JSON text, so `jsondecode` takes the password out of it.

---

**Q12. Why is the value stored as JSON?**

So that what belongs together changes together. AWS recommends a JSON text of key and value pairs for several values, and database secrets with automatic rotation must have a given structure ([What's in a Secrets Manager secret?](https://docs.aws.amazon.com/secretsmanager/latest/userguide/whats-in-a-secret.html)). `main.tf` stores `username` and `password`. The host and the port are missing, because there is no database; they would be the next keys.

---

**Q13. What happens when a secret is deleted?**

Normally nothing final for at least 7 days. The secret cannot be read any more, it can be restored until the window ends, and it costs nothing in that time ([Delete an AWS Secrets Manager secret](https://docs.aws.amazon.com/secretsmanager/latest/userguide/manage_delete-secret.html)). This project sets the window to 0, and then it is gone at once. That is right for a lab that is destroyed in the same sitting and wrong for anything else (`docs/design-decisions.md`, decision 4).

**Two Ways to Delete**

```mermaid
flowchart TD
    D[Delete the secret] --> W{Recovery window}
    W -->|7 to 30 days| S[Cannot be read, can be restored]
    S -->|restored in time| B[Back in use]
    S -->|window ends| G[Gone]
    W -->|0 days, as here| G
```

---

**Q14. The next apply fails because the name is taken, and `list-secrets` shows nothing. Why?**

Somebody deleted the secret with a recovery window. It waits, its name is taken, and AWS refuses a new secret of that name ([CreateSecret](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_CreateSecret.html)). The list leaves such secrets out unless it is asked with `--include-planned-deletion`, and the console hides them until a preference is set ([Delete an AWS Secrets Manager secret](https://docs.aws.amazon.com/secretsmanager/latest/userguide/manage_delete-secret.html)). Then there are two ways: restore and import it, or delete it for good. `docs/troubleshooting.md`, section 2, has the commands. The cleanup of deployment-01 asked with that option and found nothing (evidence section 4, block CLEANUP).

---

## Access to the Secret

**Q15. How does an application on an instance read the secret without a password of its own?**

Through its role. The instance gets an instance profile, the profile holds the role, and the software on the instance gets temporary credentials for it ([Use an IAM role to grant permissions to applications running on Amazon EC2 instances](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_use_switch-role-ec2.html)). With those it calls `GetSecretValue`. No access key lies on the disk. In deployment-01 the startup script did just that, and the first request was answered (evidence section 3, block B1).

**From the Instance to the Secret**

```mermaid
flowchart LR
    A[Application] --> P[Instance profile]
    P --> R[Role]
    R -->|temporary credentials| A
    A -->|GetSecretValue| S[(Secret)]
    R --- Y[Policy: this one ARN]
```

---

**Q16. A role has two policies. Which one says what here?**

The trust policy says who may take on the role: only the service `ec2.amazonaws.com`. The permissions policy says what the role may do: `secretsmanager:GetSecretValue` on one ARN ([Policies and permissions in IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies.html)). Both are in `main.tf`, and both read back so (evidence section 2, blocks I3 and I4). Forgetting one of them is the classic mistake: a role that nobody can use, or one that can do nothing.

---

**Q17. What is an instance profile, and why did this project need one added?**

The container through which an instance receives a role; it can hold only one ([Create a role to delegate permissions to an AWS service](https://docs.aws.amazon.com/IAM/latest/UserGuide/id_roles_create_for-service.html)). The console makes it together with a role for EC2, and through the API it is a step of its own ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)). Terraform uses the API. The earlier code had the role alone, so no instance could have used it (`docs/troubleshooting.md`, Issues Faced During Implementation). Now it is a resource in `main.tf` (`docs/design-decisions.md`, decision 7).

---

**Q18. Why does the policy name the whole ARN and not the name with a wildcard?**

Because the end of the ARN means something. AWS adds six random characters to the name, so that a secret made again under the same name has another ARN, and old permissions do not reach it ([What's in a Secrets Manager secret?](https://docs.aws.amazon.com/secretsmanager/latest/userguide/whats-in-a-secret.html)). A pattern of six question marks matches old and new alike, which is useful when the policy is written before the secret exists ([Identity-based policies](https://docs.aws.amazon.com/secretsmanager/latest/userguide/auth-and-access_iam-policies.html)). Here Terraform knows the ARN and writes it into the policy, so there is no reason to be vague (`docs/design-decisions.md`, decision 6).

---

**Q19. Why was `secretsmanager:DescribeSecret` removed from the policy?**

Because the consumer does not use it. It shows metadata and no value, so the risk was small; the reason is the habit. Each permission that nobody can explain makes the next one easier to add. The test shows that the read works without it (evidence section 3, block B1), and that is the way to answer "but we may need it".

---

**Q20. When does a secret need a resource policy?**

When its own door has to say who comes in: several identities for one secret, or identities of another account ([Resource-based policies](https://docs.aws.amazon.com/secretsmanager/latest/userguide/auth-and-access_resource-policies.html)). For one role in the same account the role's policy is enough, and the read of deployment-01 showed no resource policy (evidence section 2, block I1). A second use is to keep out administrators whose wide permissions would otherwise reach it. That one needs care, because a deny that is too wide locks out the person who would repair it (`docs/design-decisions.md`, decision 6).

---

**Q21. Who can read this secret besides the role?**

Every identity of the account whose own policies allow `secretsmanager:GetSecretValue` on all secrets, administrators among them. The evidence proves what the role can do (evidence section 3, blocks B1 to B3) and does not claim that nobody else can. It is the question that gets forgotten: least privilege for one role says nothing about the others. The answers are a resource policy, separate accounts, and looking at who reads (Q36).

---

**Q22. Does the reader need a KMS permission?**

Not with the AWS managed key. With a customer managed key it also needs `kms:Decrypt` on that key ([GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html)). The managed key can be used by everybody in the account who may use Secrets Manager, and only through the service ([Secret encryption and decryption in AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/security-encryption.html)). `main.tf` names no key, so the policy holds one action (`docs/design-decisions.md`, decision 3).

---

## Proving It Without Showing It

**Q23. How did you prove that the instance can read the password, without the password appearing anywhere?**

By asking for the secret and keeping only the label of the version. The script calls `get-secret-value` with `--query 'VersionStages[0]'`, compares the answer with `AWSCURRENT` and writes `read=ok` (`fixture.tf`). AWS must check the permission and find the version to answer at all, so the proof is as strong as with the value. The one line reached the console and was read from outside (evidence section 3, block B1).

---

**Q24. Why was a second secret asked for, one that is refused?**

Because a check that can only pass proves little. A role with rights to all secrets would have passed the first one too. The same instance asked for another secret and got `AccessDeniedException`, after its first request had succeeded (evidence section 3, block B2). The order matters: a refusal before that could also have meant that the permissions had not arrived yet.

---

**Q25. If a real instance proved it, why also the policy simulator?**

For what one should not try in earnest. The simulator said that the role may not delete, overwrite or update the secret (evidence section 3, block B3), and nobody had to attempt a deletion to find out. It evaluates policies and sends no request ([IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)), and AWS says its results can differ from the live environment ([SimulatePrincipalPolicy](https://docs.aws.amazon.com/IAM/latest/APIReference/API_SimulatePrincipalPolicy.html)). So the live read carries the proof, and the simulator widens it.

| Question | Live request | Simulator |
|---|---|---|
| Does the read work, network and key included? | Yes, B1 | No |
| Is another secret refused? | Yes, B2 | Yes, B3 |
| Would a deletion be refused? | Not tried | Yes, B3 |

---

**Q26. Why does the check insist on `implicitDeny`?**

Because it tells which kind of no it is. An implicit deny means that nothing allows the action; an explicit one comes from a statement that forbids it ([The difference between explicit and implicit denies](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_AccessPolicyLanguage_Interplay.html)). This project declares no such statement (`main.tf`), so an `explicitDeny` would mean that some other policy is at work, and the test would be measuring that one. All four refusals were implicit (evidence section 3, block B3).

---

## Terraform Patterns

**Q27. In which order does Terraform build this, and where did you have to help?**

From the references in `main.tf`: the secret before its version and before the policy that names its ARN, the role and the policy before the attachment, the role before the profile. Help was needed in one place. The instance refers to the profile and not to the attachment or the version, so without a word it could start before the permission is there. `depends_on` in `fixture.tf` says it, which is what that argument is for: a dependency the references do not show ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)).

```mermaid
flowchart TD
    S[aws_secretsmanager_secret] --> V[secret_version]
    S --> P[aws_iam_policy]
    R[aws_iam_role] --> A[policy_attachment]
    P --> A
    R --> I[instance_profile]
    I --> E[aws_instance.fixture]
    A -.->|depends_on| E
    V -.->|depends_on| E
```

---

**Q28. Why does the startup script still try up to 30 times?**

Because "created" and "in force" are two things: changes in IAM and in Secrets Manager take time to be seen everywhere ([Troubleshoot IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot.html), [Troubleshooting AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/troubleshoot.html)). `depends_on` guarantees the order and not the arrival. In deployment-01 one attempt was enough (evidence section 3, block B1), and I would keep the loop, since the next run may be less lucky.

---

**Q29. Why does `versions.tf` ask for Terraform 1.11?**

Because write-only arguments need it ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)), and a constraint is the place to say so. The earlier code allowed 1.5.0. Ephemeral blocks alone would work from 1.10 ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). For the AWS provider `versions.tf` sets the floor at 5.89 (`docs/design-decisions.md`, decision 11). The deployment ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

---

**Q30. The recovery window has a `validation` block. What for?**

To stop a wrong number early and in plain words. The provider takes 0, or 7 to 30 ([aws_secretsmanager_secret](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret)). Somebody who types 3 gets the message of `variables.tf` in the plan, before anything is created. It checks the form and not the wisdom: 0 passes, and whether 0 is right is a decision a person has to make (`docs/design-decisions.md`, decision 4).

---

**Q31. What does Terraform still store about this secret, and what if the state is lost?**

Names, ARNs, tags, the policy texts, the account number and the number of the write-only version, but no password (evidence section 2, block I6). A lost state is therefore an inconvenience and not an incident. Terraform knows only what its state maps to the code ([Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose)), so the resources would have to be imported; the secret is imported by its ARN ([aws_secretsmanager_secret](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret)). The next apply would write a new password, because the version resource starts again.

---

## Security

**Q32. The earlier code stored the password in the state. Imagine that in production: what do you do?**

Treat the password as known. Change it first, in the database and in the secret, then change the code, or the next apply stores the new one as well. Then find the copies: old state files, versions in the state bucket, saved plans, artifacts of pipelines. Deleting a file does not make a password secret again, so the change comes before the cleanup. In this project the old password belonged to no database, and the password was moved out of the state before the deployment (`docs/troubleshooting.md`, Issues Faced During Implementation).

---

**Q33. What would somebody gain who takes over the test instance?**

The one password, and nothing else of AWS: the role may read this secret only (evidence section 3, blocks B2 and B3). Getting in is hard, because there is no inbound rule and no key pair (evidence section 2, block I7), and the metadata service, which gives out the credentials, asks for a token (`fixture.tf`). In general the consumer is the weak spot of every secret: it must be able to read it, so whoever is the consumer can read it too.

---

**Q34. Encryption, least privilege, audit: does that make it compliant?**

It supports a claim and is not one. The checks show the settings of one secret at one moment (evidence section 2, blocks I1 to I7). A standard would ask for more: rotation at a set interval, a list of who may read, a review of that list, and records of the reads. Rotation is missing here (`docs/design-decisions.md`, decision 5). I would say what is shown and what is not, and leave the word to the auditor.

---

## Production Readiness

**Q35. What would you change before a real database password goes in here?**

In this order: a recovery window of 30 days (decision 4); rotation together with the database (decision 5); a remote state with locking (decision 10); a VPC endpoint, so that the instances reach the service from a private subnet and without a public address ([Using an AWS Secrets Manager VPC endpoint](https://docs.aws.amazon.com/secretsmanager/latest/userguide/vpc-endpoint-overview.html)); a look at everybody else who can read the secret (decision 6). The decisions are in `docs/design-decisions.md`.

---

**Q36. How would you monitor a secret?**

By who reads it and by what no longer happens. Every `GetSecretValue` leaves an entry in AWS CloudTrail, without the value ([GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html)). I would alarm on a read by an identity that is not on the list, on refused reads, which often mean a wrong deployment and sometimes a curious person, on a deletion, and on a rotation that failed. AWS also suggests an alarm on attempts to read a secret that is scheduled for deletion ([Delete an AWS Secrets Manager secret](https://docs.aws.amazon.com/secretsmanager/latest/userguide/manage_delete-secret.html)): it finds the application everybody had forgotten. `main.tf` declares none of these.

---

**Q37. How would you run this for dev, staging and production?**

One configuration, one state per environment, and another `project_name` and recovery window for each; both are variables in `variables.tf`. All names follow the first, so copies do not collide (`docs/design-decisions.md`, decision 9). Production belongs into an account of its own, because inside one account every administrator reaches every secret (Q21). Terraform workspaces also keep one state per copy, but HashiCorp says they are not appropriate where separate credentials and access controls are needed ([State: Workspaces](https://developer.hashicorp.com/terraform/language/state/workspaces)). And no environment ever gets a copy of another one's password: each apply generates its own.

---

**Q38. How would you turn this into a module, and what would its interface be?**

The secret, its version and the read policy go in; the role stays with the application, because one application may read several secrets. Inputs: the name, the recovery window without a default, so that nobody gets 0 by accident, and the user name. Outputs: the ARN of the secret and of the policy, never the value. `fixture.tf` stays out, because a test belongs to the one who tests, and the `provider` block does too: a module meant to be shared must not hold one ([Providers Within Modules](https://developer.hashicorp.com/terraform/language/modules/develop/providers)).

```hcl
module "db_secret" {
  source                      = "../modules/secret"
  name                        = "<name>"
  secret_recovery_window_days = 30
}
```

This is an example; the repository has no such module folder.

---

## DevOps and Platform Engineering

**Q39. How would you put a change to this project into a pipeline, and what does the pipeline get to see?**

Plan and apply as two steps with a review between them, and the apply runs exactly the saved plan ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)). The review looks for three things first: a new action or a `*` in the policy, a changed number at `secret_string_wo_version`, because then the password changes, and a secret that is to be destroyed. The saved plan is an artifact others can open, which is one more reason to have no password in it. The pipeline takes on a role for the run and holds no access key. Its role can write the secret, so it belongs to the few identities that matter most.

**From Change to Proof**

```mermaid
flowchart TD
    P[Pull request] --> V[fmt, validate]
    V --> L[plan, saved as a file]
    L --> R{Review: policy, password version, destroy}
    R -->|rejected| P
    R -->|approved| A[apply of that file]
    A --> C[Read by the role allowed, another secret refused]
```

---

**Q40. A hundred services need secrets. What does the platform offer them?**

A path that is easier than doing it wrong: a module that makes a secret and its read policy, names and tags that say who owns it, and rotation switched on where the database supports it. Each service gets a role of its own and reads its own secrets, so that one stolen session does not open a hundred doors (`docs/design-decisions.md`, decision 6). At that scale the applications cache the value ([AWS Secrets Manager best practices](https://docs.aws.amazon.com/secretsmanager/latest/userguide/best-practices.html)) and ask again when a login fails, or a rotation becomes an outage. What does not scale is a person who hands out passwords.
