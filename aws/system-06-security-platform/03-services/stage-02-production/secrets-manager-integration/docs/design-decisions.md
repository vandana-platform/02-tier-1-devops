# Design Decisions: Secrets Manager Integration

This document records the key design decisions made during the implementation of the Secrets Manager Integration module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. The Password Is in Neither the State nor a Saved Plan

**Decision:** `main.tf` generates the password with `ephemeral "random_password"` and hands it to the secret with the write-only argument `secret_string_wo`.

**Rationale:**
- Terraform does not store ephemeral resources in state or plan files ([ephemeral block reference](https://developer.hashicorp.com/terraform/language/block/ephemeral)), and it does not store the value of a write-only argument either ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)). Both halves are needed: a password from an ordinary resource would stand in the state, whatever argument takes it.
- Local state is a plaintext file ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). The earlier code kept the password there, readable for anybody with the file (`docs/troubleshooting.md`, Issues Faced During Implementation).
- In deployment-01 no field that could hold the password had any content: not in the saved plan, not in the state, and not after a refresh (evidence section 2, block I6).

**Comparison: ways to bring a generated password into the secret:**

| Way | In the state | On the screen | Source |
|---|---|---|---|
| Ordinary `random_password` and `secret_string` | Yes, in plain text | Hidden | [Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data) |
| A variable with `sensitive = true` | Yes: `sensitive` hides a value from the output and does not keep it out of the files | Hidden | [Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data) |
| Ephemeral password and `secret_string_wo`, as here | No | Hidden | `main.tf`; evidence section 2, block I6 |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A lost or shared state file does not give the password away | Terraform 1.11 or later is needed ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)) |
| Nobody needs to see the password, the author included | Terraform cannot show or compare the value; only the secret has it |
| The provider stores nothing of the value it reads ([secret_version.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/secretsmanager/secret_version.go)) | It does read it, at each refresh: whoever runs Terraform needs the right to read the value, and a debug log, written when `TF_LOG` is set ([Enable Terraform logs](https://developer.hashicorp.com/terraform/internals/debugging)), could hold it |

**When to change:** When the password comes from somewhere else, such as a database that makes its own. Then the version resource goes away and the secret is filled by what owns the password.

---

## 2. A New Password Is Written Only When a Number Is Raised

**Decision:** `main.tf` sets `secret_string_wo_version = 1`. The value of the secret changes only when somebody raises that number.

**Rationale:**
- A new password is generated in every plan and every apply, because an ephemeral value exists only during one operation. That sounds as if the secret changed each time, and it does not.
- Terraform cannot know whether a write-only value changed, since it stores none. It stores the version argument beside it and acts on a change of that ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)). The provider's page says the same for this resource: increment the number when an update is required ([aws_secretsmanager_secret_version](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret_version)).
- In deployment-01 a second plan after the apply said "No changes" (evidence section 2, block I6), and the secret had exactly one version (evidence section 2, block I2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Ordinary applies do not disturb whoever uses the password | A change of `db_username` alone does not reach the secret either, until the number is raised |
| A new password is a visible, reviewed change of one line | The plan shows the number and cannot show what the new value will be |

**When to change:** Raise the number for every new password. When passwords are to change on a schedule, leave this argument alone and use rotation (decision 5).

---

## 3. The AWS Managed Key

**Decision:** `main.tf` names no key, so the secret is encrypted with the AWS managed key `aws/secretsmanager`.

**Rationale:**
- AWS recommends this key for most cases, and it has no cost. A customer managed key is for access from another account or for a key policy of your own ([AWS Secrets Manager best practices](https://docs.aws.amazon.com/secretsmanager/latest/userguide/best-practices.html)). This project needs neither.
- With this key a reader needs only `secretsmanager:GetSecretValue`. With a customer managed key the reader also needs `kms:Decrypt` on it ([GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html)).
- In deployment-01 the read of the secret named no key (evidence section 2, block I1). That is how AWS shows the managed key: `DescribeSecret` gives no key identifier for it ([Secret encryption and decryption in AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/security-encryption.html)).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No key to pay for, to maintain or to delete by mistake | Its key policy cannot be changed ([Secret encryption and decryption in AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/security-encryption.html)), so the key adds no second lock of your own |
| One permission is enough for a reader | The secret cannot be shared with another account ([AWS Secrets Manager best practices](https://docs.aws.amazon.com/secretsmanager/latest/userguide/best-practices.html)) |

**When to change:** When another account must read the secret, or when a rule asks for control over the key. Set `kms_key_id` and add `kms:Decrypt` on that key to the policy.

---

## 4. A Recovery Window of 0 Days

**Decision:** `variables.tf` sets `secret_recovery_window_days` to 0, so a destroy deletes the secret at once and for good.

**Rationale:**
- Said openly: this is a lab setting, on a project of the production stage. AWS makes the deletion of a secret difficult on purpose, with a window of at least 7 days in which it can be restored ([Delete an AWS Secrets Manager secret](https://docs.aws.amazon.com/secretsmanager/latest/userguide/manage_delete-secret.html)).
- With a window the secret keeps its name while it waits. AWS refuses to create a secret of a name that is scheduled for deletion ([CreateSecret](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_CreateSecret.html)), so the next apply of this lab would fail.
- No database and no program uses this password, so nothing is lost with it. After the destroy of deployment-01 the name was free, also among the secrets scheduled for deletion (evidence section 4, block CLEANUP).
- The variable accepts 0, or 7 to 30, the values the provider allows ([aws_secretsmanager_secret](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret)). A validation in `variables.tf` refuses anything else before a plan is made.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The project can be applied and destroyed again and again | One wrong destroy and the password is gone. Nobody can bring it back |
| Nothing stays behind | A reader who copies the default into real use copies the risk |

**When to change:** Before the first real password. Set 30, the default of the provider ([aws_secretsmanager_secret](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/secretsmanager_secret)), and give the secret a state of its own, so that no destroy of something else can reach it.

---

## 5. No Rotation

**Decision:** `main.tf` declares no rotation. The password stays the same until somebody raises the number of decision 2.

**Rationale:**
- Rotation updates the credential in the secret and in the database or service that accepts it ([Rotate AWS Secrets Manager secrets](https://docs.aws.amazon.com/secretsmanager/latest/userguide/rotating-secrets.html)). This project has no database, so there would be nothing to rotate against.
- For a secret that neither an AWS service nor a partner manages, rotation runs a Lambda function ([Rotate AWS Secrets Manager secrets](https://docs.aws.amazon.com/secretsmanager/latest/userguide/rotating-secrets.html)). That is a function, a role and a network path of its own, larger than this whole project.
- In deployment-01 rotation read back as not set (evidence section 2, block I1).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Six resources that can be read in one sitting | A password that never changes is more likely to be compromised with time ([AWS Secrets Manager best practices](https://docs.aws.amazon.com/secretsmanager/latest/userguide/best-practices.html)) |
| No function that can change the secret | A change by hand can put the secret and the database out of step |

**Recommended next step:** Once a database uses the secret, turn on automatic rotation: managed rotation where the database service offers it, a Lambda function where not.

---

## 6. One Action on One Secret, and No Policy on the Secret Itself

**Decision:** The policy in `main.tf` allows `secretsmanager:GetSecretValue` on the ARN of this secret. There is no wildcard, no second action and no resource policy.

**Rationale:**
- Reading the value is all that a consumer does. The earlier code also allowed `secretsmanager:DescribeSecret`; nothing needed it, so it was removed.
- The ARN comes from the resource and ends in six random characters. A secret made again under the same name has another ARN, and access to the old one does not carry over ([What's in a Secrets Manager secret?](https://docs.aws.amazon.com/secretsmanager/latest/userguide/whats-in-a-secret.html)). A pattern of six question marks would match both ([Identity-based policies](https://docs.aws.amazon.com/secretsmanager/latest/userguide/auth-and-access_iam-policies.html)).
- A resource policy serves to give several identities, or other accounts, access to one secret ([Resource-based policies](https://docs.aws.amazon.com/secretsmanager/latest/userguide/auth-and-access_resource-policies.html)). Here one role reads it, and the role's own policy says so.
- In deployment-01 the policy read back with this one action and this one ARN (evidence section 2, block I4). The simulator allowed the read, and refused another secret and three ways to change or delete this one (evidence section 3, block B3).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A stolen session of this role gives one password and no list of others | Each further secret needs a change here, reviewed like code |
| Who may read is written in one place | It does not say who else may: any identity of the account with wide permissions can read the secret too. No resource policy narrows that |

**When to change:** When the secret matters more than the convenience of administrators. Then add a resource policy that denies every identity but the named ones, and test it with an identity that can still repair it.

---

## 7. The Role Comes With an Instance Profile

**Decision:** `main.tf` declares the role with a trust for `ec2.amazonaws.com`, and an instance profile that holds it.

**Rationale:**
- An instance receives a role through an instance profile, and a role made through the API has none until one is created ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)). The earlier code had the role alone, so no instance could have used it.
- With the profile an application gets temporary credentials, and no access key lies on a disk ([IAM roles for Amazon EC2](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/iam-roles-for-amazon-ec2.html)).
- It is a separate resource of the project and not of the test fixture, because the role is of no use without it. In deployment-01 the profile held this one role (evidence section 2, block I3).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The role can be used as it stands | Whoever may pass the role to an instance and log in there can read the secret |
| One resource and no cost | It serves Amazon EC2 only. A function or a container needs another trust |

**When to change:** When the consumer is not an instance. Change the service in the trust policy, and drop the profile.

---

## 8. The Proof Is a Real Read That Never Shows the Value

**Decision:** `fixture.tf` declares one small instance with the instance profile, off by default. Its startup script asks for the secret and writes one line to the console: whether it was allowed, the label of the version, and the error code for another secret.

**Rationale:**
- A policy that looks right is not yet a secret that can be read. The instance goes the whole way: profile, role, network, policy, key. In deployment-01 it was allowed at its first request and refused another secret (evidence section 3, blocks B1 and B2).
- The value cannot leak from the proof. The request keeps `VersionStages[0]` of the answer and nothing else, so the script never prints the value and never writes it to a file (`fixture.tf`). Of an error it keeps the code only, because the text names the role with the account number.
- The instance has a public address, because Secrets Manager is reached over the internet from the default VPC. It has no inbound rule and no key pair, and only HTTPS goes out (evidence section 2, block I7).

**Comparison: ways to prove who can read the secret:**

| Way | What it proves | Can it show the value | Source |
|---|---|---|---|
| Reading the policy | What was written | No | Evidence section 2, block I4 |
| The policy simulator | What the policies decide. It sends no request to the service, and results can differ from the live environment | No | [IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html), [SimulatePrincipalPolicy](https://docs.aws.amazon.com/IAM/latest/APIReference/API_SimulatePrincipalPolicy.html) |
| An instance that asks, as here | That the read works, with everything in between | Not as this script asks | `fixture.tf` |
| A person who reads it in a terminal | The same, for that person | Yes | [GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Behavior is proven, and the proof is part of the repository | An instance, a public address and a disk cost money for the length of the test |
| A reader who wants only the secret gets only that | More code for the test than for the secret |

**When to change:** When the project gets a real consumer. Then its own health check is the proof, and the fixture goes away.

---

## 9. Names, Tags and Outputs From One Variable

**Decision:** `variables.tf` declares `project_name`. `main.tf` and `fixture.tf` build every name from it, `provider.tf` sets the tags `Project`, `Tier` and `ManagedBy` once in `default_tags`, and `outputs.tf` returns the name and the ARN of the secret and of the role.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. In deployment-01 every taggable resource carried the default tags (evidence section 2, block I5), and the cleanup searched the Region by the `Project` tag (evidence section 4, block CLEANUP).
- A consumer needs the name of the secret and the role, not the password. So no output holds it, and the description of each ARN in `outputs.tf` says that it holds the account number.
- The user name `dbadmin` is in the code. It is a default of a lab and no secret (`variables.tf`).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Names and tags cannot differ | A name in clear text tells what the secret is for. Names, descriptions and tags are not encrypted ([Secret encryption and decryption in AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/security-encryption.html)) |
| A leftover is found by its tag | A new `project_name` means a new secret with a new password, and the old one is deleted |

**When to change:** When several environments share one account. Give each its own `project_name`.

---

## 10. Local State, No Backend

**Decision:** The `terraform` block in `versions.tf` declares no backend, and no other file does. State is the file `terraform.tfstate` in this folder and is never committed.

**Rationale:**
- One person applies and destroys this project in one sitting.
- A remote backend needs resources of its own, which would have to exist before this project and outlive it.
- The usual reason against a local file, a password in plain text, does not hold here (decision 1).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs on the local file system ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| No extra resources to clean up | The file still holds the account number and the policy texts, and it stays private |

**Production mitigations:**
1. A remote backend with locking and encryption at rest. The S3 backend locks with `use_lockfile`, and HashiCorp points to Bucket Versioning for its bucket ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)).
2. State access limited to the people and pipelines that run Terraform.

---

## 11. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.11.0`, the AWS provider `~> 5.89` and the random provider `~> 3.7`. The lock file `.terraform.lock.hcl` is committed and holds the exact versions, 5.100.0 and 3.8.1.

**Rationale:**
- The floor of Terraform follows from decision 1: write-only arguments need 1.11 ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)). The other projects of this repository ask for 1.5.0. With that floor an older Terraform would pass the version check and then meet arguments it does not know.
- `~>` lets only the last named part of a version increase ([Version constraints](https://developer.hashicorp.com/terraform/language/expressions/version-constraints)), so an upgrade to the next major version of a provider is a decision and not an accident.
- The lock file records the versions Terraform selected, so that it makes the same decisions again ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)).
- Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 for AWS (evidence section 1, block VERSIONS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| An old Terraform is stopped at once, with a clear message | A machine with an older Terraform cannot run this project |
| The same providers on every machine | Moving to a newer one is a deliberate step: `terraform init -upgrade`, then a review of the plan |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.
