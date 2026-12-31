# Design Decisions: RDS PostgreSQL Baseline

This document records the key design decisions made during the implementation of the RDS PostgreSQL Baseline module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. RDS Makes the Password and Keeps It

**Decision:** `main.tf` sets `manage_master_user_password = true`. RDS generates the password of the master user and stores it in AWS Secrets Manager. The code has no variable, no generator and no output for it.

**Rationale:**
- What Terraform never receives, it cannot store. The provider writes a password that it is given into the state in plain text ([aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)). With a password made by RDS it gets the ARN of the secret and nothing else ([instance.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/rds/instance.go)).
- RDS changes the password every seven days by default ([Password management with Amazon RDS and AWS Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)). Nobody has to write or run anything for that.
- The earlier code took the password from a variable that had a default in the public repository (`docs/troubleshooting.md`, Issues Faced During Implementation). A password that has stood there must not be used anywhere, whatever the code says today.
- In deployment-01 no password field had content: not in the plan, not in the state, not after a refresh. The secret belonged to RDS and had its rotation on (evidence section 2, block I6).

**Comparison: ways to give a database its first password:**

| Way | In the state | Who changes it later | Source |
|---|---|---|---|
| A variable and `password` | Yes, in plain text, also when the variable is `sensitive` | You | [Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data), [aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance) |
| An ephemeral value and `password_wo` | No, but Terraform 1.11 is needed | You, by raising a number in the code | [Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only) |
| `manage_master_user_password`, as here | No | RDS, on a schedule | `main.tf`; evidence section 2, block I6 |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No file and no person has to hold the password | Applications must read the secret again after a rotation. One that keeps the old password is locked out |
| The secret is deleted together with the database ([Password management with Amazon RDS and AWS Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)) | It costs money as long as the database exists, and its name is made by RDS and says nothing |
| Reading it is a permission in IAM | Every identity of the account that may read all secrets may read this one too |

**When to change:** When a read replica is needed: RDS cannot create one from a PostgreSQL database whose password it manages in this way ([Password management with Amazon RDS and AWS Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)). Then use the write-only argument with a secret and a rotation of your own.

---

## 2. A Network Without a Way to the Internet

**Decision:** `main.tf` creates a VPC with two private subnets and nothing that leads out: no internet gateway, no NAT gateway, no route. The database has `publicly_accessible = false`.

**Rationale:**
- Two things would have to go wrong before the internet could reach this database. `publicly_accessible` alone is one switch; a network without a gateway is a second barrier that does not depend on it.
- Two subnets in two zones are not a luxury. A DB subnet group must cover at least two zones, also for a database in one ([Creating an Amazon RDS DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_CreateDBInstance.html)).
- Both subnets use the main route table of the VPC. A table of their own would hold the same one route.
- In deployment-01 the VPC had no internet gateway, and its one route was the local one (evidence section 2, block I5). The name of the database led to an address inside the VPC (evidence section 3, block B1).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nobody outside the VPC can reach the database, whatever a security group says | Nobody can look into it from a laptop either. That takes a machine inside, a VPN or a peering |
| Nothing to pay for a NAT gateway | What runs in this VPC reaches AWS services only through endpoints |

**When to change:** When an application moves in that needs the internet. Give it subnets and a route of its own, and leave the two subnets of the database as they are.

---

## 3. A Security Group as the Way In

**Decision:** `main.tf` declares two groups. The database accepts TCP port 5432 from members of the group `client` and from no address range, and it has no outbound rule. The group `client` may open that one port inside the VPC.

**Rationale:**
- The source of a rule can be another security group, and then every instance that carries it may connect ([Scenarios for accessing a DB instance in a VPC](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_CommonTasks.Connect.ScenariosForAccess.html)). Access is then a property of the machine, not of the address it happens to have.
- The earlier code let in the whole address range of the VPC. Anything that ever ran there could have tried a password.
- The group `client` is part of the project and not of the test fixture, because without it nobody could be let in without a change of this code.
- Both empty sides are written as `ingress = []` and `egress = []`. So a rule that somebody adds by hand shows up in the next plan.
- In deployment-01 the rules read back exactly so (evidence section 2, block I4). That a machine outside the group is refused was read from the rules; no second machine tried it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| To give an application access, attach one group to it | Whoever may attach security groups may give access to the database |
| No list of addresses to keep up to date | It works inside this VPC. A client in another network needs a rule of its own |

**When to change:** When clients with different rights appear. Give each kind its own group and its own rule, and its own user in the database.

---

## 4. Only Encrypted Connections, Only SCRAM Passwords

**Decision:** The parameter group in `main.tf` sets `rds.accepted_password_auth_method` to `scram`. It does not set `rds.force_ssl`, because that is 1 by default for this version.

**Rationale:**
- `rds.force_ssl` is 1 for PostgreSQL 15 and later, and then a connection without encryption is rejected ([Using SSL with a PostgreSQL DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html)). Relying on a default is a choice, so it was checked in two ways: the value read back as 1 (evidence section 2, block I3), and the server refused an open connection (evidence section 3, block B2).
- SCRAM is a challenge and response procedure and is considered more secure than MD5. The default accepts both; `scram` makes it a requirement ([Using SCRAM for PostgreSQL password encryption](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL_Password_Encryption_configuration.html)).
- To change such a parameter, a parameter group of your own is needed ([Using SSL with a PostgreSQL DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html)). That is why the project has one for a single setting.
- Encryption alone does not say who is on the other side. The client has to check the certificate as well, which this code cannot force. The test does it: TLS 1.3, with the certificate and the name of the server verified (evidence section 3, block B3).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| A password never crosses the network in a form that can be used again | Old drivers fail. JDBC before 42.2.0, for example, does not support SCRAM ([Using SCRAM for PostgreSQL password encryption](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL_Password_Encryption_configuration.html)) |
| One line of code | Whoever reads the code must know the default of `rds.force_ssl`. A comment in `main.tf` says it |

**When to change:** When a rule asks for the setting to be visible in the code. Then add `rds.force_ssl` with the value 1 to the parameter group.

---

## 5. The Smallest Database That Shows Everything

**Decision:** `main.tf` asks for a `db.t3.micro` with 20 GiB of `gp3` storage, encrypted with the AWS managed key `aws/rds`.

**Rationale:**
- 20 GiB is the smallest gp3 volume for this engine ([create-db-instance](https://docs.aws.amazon.com/cli/latest/reference/rds/create-db-instance.html)), and gp3 brings 3,000 operations per second at this size ([Amazon RDS DB instance storage](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Storage.html)).
- Encryption can be chosen only when the database is created. Neither turning it on nor changing the key is possible later ([Encrypting Amazon RDS resources](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Overview.Encryption.html)). So it is on from the start, although no data is worth it yet. The earlier code left it off.
- No key is named, so RDS uses the AWS managed key ([AWS KMS key management](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Overview.Encryption.Keys.html)). It needs no policy of its own in the code.
- In deployment-01 class, storage and encryption read back so, and the key had the alias `aws/rds` (evidence section 2, block I1).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The lowest price that still is a real database | Class and storage are not sized for any load. Surplus CPU costs extra, because `db.t3` runs in unlimited mode ([DB instance class types](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.DBInstanceClass.Types.html)) |
| Storage, backups and snapshots are encrypted without any work | The managed key cannot be managed, rotated or deleted by you ([AWS KMS key management](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Overview.Encryption.Keys.html)) |

**Production mitigations:**
1. Measure the load, then choose a class with fixed performance, and set `max_allocated_storage`, so that the storage can grow by itself.
2. Name a customer managed key when a rule asks for control over it. Do it before the first apply.

---

## 6. One Zone

**Decision:** `main.tf` sets `multi_az = false`. There is one database instance and no standby.

**Rationale:**
- Said openly: this is not highly available. If the zone fails, the database is gone until the zone is back or a backup is restored.
- With Multi-AZ, RDS keeps a synchronous standby in another zone and moves to it by itself ([Multi-AZ DB instance deployments for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZSingleStandby.html)), typically within 60 to 120 seconds ([Failing over a Multi-AZ DB instance for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html)). A lab that is destroyed right after its checks has no use for that and would pay for a second instance.
- The network is ready for it. The subnet group already covers two zones (evidence section 2, block I2), so the change is one word in `main.tf`.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| One instance to pay for | A failure of the zone, and maintenance too, interrupt the service |
| Simpler to understand and faster to create | Nothing in this project shows a failover |

**Production mitigations:**
1. `multi_az = true`.
2. A test of the failover before anybody relies on it.

---

## 7. One Day of Backups and Nothing Kept After the Destroy

**Decision:** `main.tf` sets `backup_retention_period = 1`, `delete_automated_backups = true`, `skip_final_snapshot = true` and `deletion_protection = false`.

**Rationale:**
- Said openly: none of these four settings is meant for real data. They are chosen for one reason: this database is created and destroyed in one sitting and holds nothing.
- One day, and not zero, so that automated backups exist and could be checked. The range is 0 to 35 days, and 0 turns them off ([Backup retention period](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_WorkingWithAutomatedBackups.BackupRetention.html)).
- Without a final snapshot there is nothing to restore from after the deletion ([Deleting a DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_DeleteInstance.html)). A snapshot would stay behind, cost money and keep the next cleanup from being clean.
- After the destroy of deployment-01 no database, no snapshot, no kept backup and no secret was left (evidence section 4, block CLEANUP).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The project can be applied and destroyed again and again | One wrong destroy, and everything in the database is gone |
| No leftover that costs money | A reader who copies these four lines into real use copies the risk |

**Production mitigations:**
1. `deletion_protection = true`. RDS then refuses to delete the database, also when Terraform asks ([Deleting a DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_DeleteInstance.html)).
2. `skip_final_snapshot = false` with a `final_snapshot_identifier`.
3. A retention that fits how late a mistake is noticed, and a restore that has been tried.

---

## 8. PostgreSQL 16, With Minor Upgrades by Itself

**Decision:** `main.tf` sets `engine_version = "16"` with `auto_minor_version_upgrade = true`. It does not set `engine_lifecycle_support`.

**Rationale:**
- With automatic minor upgrades on, the provider accepts the major version alone ([aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)). A full number would become a difference in the plan as soon as RDS upgrades.
- Minor upgrades come in the maintenance window ([Automatic minor version upgrades for RDS for PostgreSQL](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_UpgradeDBInstance.PostgreSQL.Minor.html)). Major ones can break an application and must be started by hand ([Upgrades of the RDS for PostgreSQL DB engine](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_UpgradeDBInstance.PostgreSQL.html)).
- In deployment-01 the version was 16.16 (evidence section 2, block I1).
- Leaving `engine_lifecycle_support` out has a meaning. The default enrolls the database in RDS Extended Support ([CreateDBInstance](https://docs.aws.amazon.com/AmazonRDS/latest/APIReference/API_CreateDBInstance.html)). It costs nothing while the major version is in standard support, and after that date AWS charges for it ([Overview of Amazon RDS Extended Support](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/extended-support-overview.html)). For a lab that is destroyed right after its checks that does not matter.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Security fixes arrive without a change of the code | An upgrade needs downtime, at a time the maintenance window sets |
| The plan stays quiet after an upgrade | Two deployments from the same code can run different minor versions |

**When to change:** For a database that is to live for years, decide on Extended Support at the start. With `open-source-rds-extended-support-disabled` there is no surprise on the bill, and a major upgrade has to be done in time.

---

## 9. The Proof Is a Real Login That Never Shows the Password

**Decision:** `fixture.tf` declares one small instance with what it needs to read the secret, off by default. Its program checks the network, asks for an open connection, verifies the certificate, logs in, and then tries a wrong password. It writes one line of fixed words and codes to the console.

**Rationale:**
- Settings that look right are not yet a database that can be used. The instance goes the whole way an application would go, and it also tries what must fail. In deployment-01 every step ended as it should (evidence section 3, blocks B1 to B5).
- The VPC has no way out, so the instance can install nothing, not even a PostgreSQL client. The program therefore speaks the protocol itself, with the standard library of Python.
- The secret is reached through an interface endpoint in the VPC. Its policy and the policy of the role both allow one action on this one secret (evidence section 2, block I8).
- The password is held in memory only and is never written or printed. Of an error the program keeps the code, because a message can name an address or a user (`fixture.tf`).
- The certificate in `certs/` is the public root certificate of RDS for `us-east-1`. It is no secret; it belongs to the code, because the instance cannot download it.

**Comparison: ways to prove that the database can be used:**

| Way | What it proves | Can it show the password | Source |
|---|---|---|---|
| Reading the settings | What was configured | No | Evidence section 2, block I1 |
| An open port | That the network lets a client in | No | Evidence section 3, block B1 |
| A login from an instance, as here | Network, certificate, permission and password together | Not as this program does it | `fixture.tf`; evidence section 3, block B4 |
| A person with a client and the password | The same, for that person | Yes, on a screen or in a history | [Password management with Amazon RDS and AWS Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The proof is part of the repository and can be repeated | An endpoint, an instance and a disk cost money for the length of the test |
| A reader who wants only the database gets only that | A program that speaks a protocol is more to read than the database itself |

**When to change:** When the project gets a real client. Then its health check is the proof, and the fixture goes away.

---

## 10. Names, Tags and Outputs From One Variable

**Decision:** `variables.tf` declares `project_name`. `main.tf` and `fixture.tf` build every name from it, `provider.tf` sets the tags `Project`, `Tier` and `ManagedBy` once in `default_tags`, and `outputs.tf` returns six values that a client or an operator needs.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. In deployment-01 every resource that takes tags carried them (evidence section 2, block I7), and the cleanup searched the Region by the `Project` tag (evidence section 4, block CLEANUP).
- An application needs the endpoint, the port and the ARN of the secret, and never the password. So the ARN is an output, and its description in `outputs.tf` says that it holds the account number.
- The user name `dbadmin` is in the code. It is a default of a lab and no secret (`variables.tf`).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Names and tags cannot differ | The name is chosen once. A new value later touches almost every resource, and some of them can only be replaced |
| A leftover is found by its tag | The secret made by RDS carries none of the tags. It has to be looked for by its own name |

**When to change:** When several environments share one account. Give each its own `project_name`.

---

## 11. Local State, and Versions Held by a Lock File

**Decision:** The `terraform` block in `versions.tf` declares no backend, so state is the file `terraform.tfstate` in this folder. The same block asks for Terraform `>= 1.5.0` and the AWS provider `~> 5.0`; the committed `.terraform.lock.hcl` holds the exact version, 5.100.0.

**Rationale:**
- One person applies and destroys this project in one sitting. A remote backend needs resources of its own, which would have to exist before this project and outlive it.
- The usual reason against a local file, a password in plain text, does not hold here (decision 1).
- The constraints are those of the other projects of this repository. Nothing in the code needs a newer Terraform.
- The lock file records the version Terraform selected, so that it makes the same decision again ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)). Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs on the local file system ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| The same provider on every machine | A lost state file leaves a running database that Terraform does not know and that costs money |

**Production mitigations:**
1. A remote backend with locking and encryption at rest. The S3 backend locks with `use_lockfile`, and HashiCorp points to Bucket Versioning for its bucket ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)).
2. A state of its own for the database, so that no destroy of something else can reach it.
