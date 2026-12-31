# Interview Questions: RDS PostgreSQL Baseline

DevOps-level interview questions on Amazon RDS for PostgreSQL, on putting a database into a private network and on keeping its password out of every file, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/rds-postgres-baseline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational RDS Concepts

**Q1. What is Amazon RDS, and what does this project create with it?**

A managed service for relational databases: AWS runs the machine, the backups, the patches and the detection of failures, and you get a database to connect to ([What is Amazon Relational Database Service (Amazon RDS)?](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Welcome.html)). This project creates one PostgreSQL 16 database in a private network of its own, eight resources in `main.tf`. A test fixture of seven more proved that one can log in (evidence section 1, block APPLY) and is off by default (`docs/design-decisions.md`, decision 9).

---

**Q2. What do you give up when you use RDS and not PostgreSQL on an instance of your own?**

The machine. RDS gives no access to the host and restricts what needs high privileges ([Amazon RDS Custom](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-custom.html)). You cannot edit `pg_hba.conf`, install any extension you like or read the disk. In return backups, patching of the system and of the database are not your work. I would run PostgreSQL myself only for something RDS does not offer, and name that reason.

| Task | On an instance of your own | On RDS |
|---|---|---|
| Patch the operating system and the database | You | AWS |
| Backups | You | AWS, for as many days as you set |
| Schema, queries, users | You | You |
| Who may connect | You | You |

The first two rows are from the page linked above; the last two are `main.tf` and what no service can do for you.

---

**Q3. What is a DB instance, and how is it different from a database?**

The DB instance is the server with its class, storage and endpoint. The databases live inside it. This project's instance is `tier2-rds-postgres-baseline-db`, and the first database in it is `appdb` (`main.tf`). It matters when somebody says "delete the database": a `DROP DATABASE` removes one of them, a `terraform destroy` removes the server with all of them.

---

**Q4. What is a DB subnet group, and why two zones for a database in one?**

It names the subnets RDS may use. AWS wants at least two zones in it, so that a change to Multi-AZ stays possible ([Creating an Amazon RDS DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_CreateDBInstance.html)). In deployment-01 the group held a subnet in each of two zones (evidence section 2, block I2), and RDS put the database into the second one, `us-east-1b` (evidence section 2, block I1). The code never said which. The test instance was in the other zone and reached it all the same.

---

**Q5. What is a parameter group, and why does this project have one?**

The configuration of the database engine, as a resource of its own. On your own server it would be `postgresql.conf`. To change a setting you need a group of your own ([Using SSL with a PostgreSQL DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html)), even for a single one. Here that setting is `rds.accepted_password_auth_method` = `scram` (`main.tf`; evidence section 2, block I3). Some parameters work at once and others only after a reboot ([Troubleshooting for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Troubleshooting.html)), and it is good to know which before a change in production.

---

**Q6. What does this project cost, and what drives the price of a database?**

A price per hour for the class, one per gigabyte and month for the storage, and one for the secret. The rates the deployment was planned with, and their source, are in `docs/setup-guide.md`, step 10. In the test the fixture cost about as much as the database. In real use four things move the price: the class, a second zone, the storage with its backups, and time. A forgotten test database costs the same on a Sunday, which is why the cleanup of this project is checked and not assumed (evidence section 4, block CLEANUP).

---

## The Database and Its Settings

**Q7. Multi-AZ or a read replica?**

They answer different questions. Multi-AZ is for availability: a synchronous standby in another zone that takes over and cannot be read from ([Multi-AZ DB instance deployments for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZSingleStandby.html)). A read replica is for load: a copy that follows asynchronously and answers reads ([Working with DB instance read replicas](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_ReadRepl.html)). This project has neither (`docs/design-decisions.md`, decision 6).

**Two Kinds of Copy**

```mermaid
flowchart LR
    A[Application] -->|reads and writes| P[(Primary, zone a)]
    P -->|synchronous| S[(Standby, zone b)]
    P -->|asynchronous| R[(Read replica)]
    A -->|reads only| R
    S -.->|takes over when the primary fails| A
```

---

**Q8. What happens to the application during a failover?**

Its connections break, and the name of the endpoint soon leads to the other server. AWS gives 60 to 120 seconds as typical ([Failing over a Multi-AZ DB instance for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.MultiAZ.Failover.html)). So the application must connect by name, must not remember the address, and must try again. This project shows no failover, because it has one zone (`docs/design-decisions.md`, decision 6); I would say that and not claim it.

---

**Q9. How do automated backups work, and what can you restore?**

RDS takes a daily snapshot and saves the transaction logs every five minutes, so any moment inside the retention can be restored, up to about five minutes ago. The restore always makes a new DB instance and leaves the old one alone ([Restoring a DB instance to a specified time for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_PIT.html)). Two things surprise people: the new instance has another endpoint, and it gets the default parameter group unless you name yours. Here the retention is one day (evidence section 2, block I1), enough for a lab and for nothing else.

---

**Q10. Which four settings of this project would you never copy into production?**

`skip_final_snapshot = true`, `deletion_protection = false`, `backup_retention_period = 1` and `multi_az = false`. All four are in `main.tf`, and each is right for a database that is destroyed right after its checks and holds nothing (`docs/design-decisions.md`, decisions 6 and 7). Together they mean that one wrong command removes the data and every way back. I would turn on the protection first, because it stops the mistake; the others only help afterwards.

---

**Q11. Why is storage encryption on for an empty lab database?**

Because it cannot be turned on later. Neither the encryption nor the key of an existing DB instance can be changed ([Encrypting Amazon RDS resources](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Overview.Encryption.html)); you would have to build a new one from a snapshot and move everybody over. Settings of that kind deserve attention on the first day. Others, such as the class or the retention, can wait. `main.tf` sets it, and it read back with the AWS managed key (evidence section 2, block I1).

---

**Q12. The code says version 16, the evidence says 16.16. Is that drift?**

No. With automatic minor upgrades on, the provider accepts the major version alone and treats what runs as a match ([aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)). A second plan said "No changes" (evidence section 2, block I9). Minor versions come by themselves in the maintenance window; a major one must be started by hand, because it can break the application ([Upgrades of the RDS for PostgreSQL DB engine](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_UpgradeDBInstance.PostgreSQL.html)).

---

**Q13. What is RDS Extended Support, and why should you know about it on the first day?**

After the end of standard support for a major version, AWS goes on patching it for a price. A DB instance is enrolled by default when nobody says otherwise ([Overview of Amazon RDS Extended Support](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/extended-support-overview.html)). So a database that nobody looks at gets more expensive one day, without any change. This project leaves the default, which is of no consequence for a short test (`docs/design-decisions.md`, decision 8). For a long life it is a choice between a bill and a date for the upgrade.

---

**Q14. What does the `t3` in `db.t3.micro` mean for a database?**

That it has a small baseline of CPU and may use more for a while. On RDS these classes run in unlimited mode ([DB instance class types](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/Concepts.DBInstanceClass.Types.html)), so a busy database does not get slow, it gets expensive. The metric to watch is `CPUSurplusCreditsCharged` ([Amazon CloudWatch metrics for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-metrics.html)). If it is regularly above zero, a class with fixed performance is probably the better buy (`docs/design-decisions.md`, decision 5).

---

## The Network Around It

**Q15. Who can reach this database, and how do you know?**

Machines inside the VPC that carry the client security group, on port 5432. There are three barriers: no public address, no internet gateway, and one rule that names one group (`main.tf`). I know it from the settings, which read back so (evidence section 2, blocks I1, I4 and I5), and from a login that worked from a machine with that group (evidence section 3, block B4). What was not tried is a machine without the group; the evidence says that openly.

**The One Way In**

```mermaid
flowchart LR
    I[Internet] -.->|no gateway| V
    subgraph V[VPC without a way out]
        C[Client with the group client-sg] -->|TCP 5432| D[(PostgreSQL, group rds-sg)]
        O[Any other machine] -.->|no rule| D
    end
```

---

**Q16. Why does the rule name a security group and not an address range?**

Because addresses say where a machine is and a group says what it is. The source of a rule can be another group, and then everything that carries it may connect ([Scenarios for accessing a DB instance in a VPC](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_CommonTasks.Connect.ScenariosForAccess.html)). A new application server needs no change of the database's rules. The earlier code allowed the whole network, which would have let in every test machine anybody ever starts there (`docs/troubleshooting.md`, Issues Faced During Implementation).

---

**Q17. `publicly_accessible` is false. Is the database private then?**

It is a good start and not the whole answer. The switch decides whether the database gets a public address beside the private one; the subnets and the security group decide whether anybody can use it ([Working with a DB instance in a VPC](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html)). Here all of them say no: the name led to an address inside the VPC (evidence section 3, block B1), and there is no gateway (evidence section 2, block I5). In a review I look at all three, because each is one careless change away from being wrong (`docs/design-decisions.md`, decision 2).

---

**Q18. The VPC has no way out. How did the test instance get the password from an AWS service?**

Through an interface endpoint. It puts a network interface with a private address into the subnet, and with private DNS the usual name of the service leads there ([Access an AWS service using an interface VPC endpoint](https://docs.aws.amazon.com/vpc/latest/privatelink/create-interface-endpoint.html)). That needs DNS host names and DNS resolution in the VPC, which is why both are on in `main.tf`. The endpoint has a policy of its own, and here it allows one action on one secret (`fixture.tf`; evidence section 2, block I8).

---

**Q19. A developer wants to look into the database from a laptop. What do you offer?**

Not a public address. The usual ways are a VPN into the network, or a machine inside it that one reaches through Session Manager, which needs no open inbound port and no bastion host ([AWS Systems Manager Session Manager](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager.html)). Both leave the settings of the database as they are. This project offers neither, because nobody needs to look into an empty database (`docs/design-decisions.md`, decision 2). I would also ask what the developer needs to see; often it is a copy without personal data, and not production.

---

## Password, Encryption and Proof

**Q20. Where is the password of this database, and who has read it?**

It is in AWS Secrets Manager, in a secret that RDS made. It is not in the code, the plan, the state or the evidence (evidence section 2, block I6). The program of the test instance read it, under the role of the instance, and held it in memory only (`fixture.tf`). Terraform did not: for this database the provider gets the ARN of the secret and does not ask for its value ([instance.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/rds/instance.go)). What I cannot claim is that nobody else can read it: every identity with a wide enough permission can.

**The Way of the Password**

```mermaid
flowchart LR
    R[Amazon RDS] -->|makes and rotates| S[(AWS Secrets Manager)]
    S -->|GetSecretValue, one role| C[Client in the VPC]
    C -->|SCRAM over TLS| D[(PostgreSQL)]
    T[Terraform] -.->|knows the ARN only| S
```

---

**Q21. The password changes every seven days. What does that mean for an application?**

That it must not keep it. The default is seven days, and nothing has to change in the database for it ([Password management with Amazon RDS and AWS Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html)). An application that reads the secret once at the start works for some days and then fails at the next new connection. The right behavior: cache it, and when a login is refused, read it again and try once more. The code to look for is `28P01` ([PostgreSQL Error Codes](https://www.postgresql.org/docs/16/errcodes-appendix.html)), and `docs/troubleshooting.md`, section 4, has the case.

**A Client That Survives a Rotation**

```mermaid
flowchart TD
    A[Open a connection with the cached password] --> B{Answer}
    B -->|works| C[Go on]
    B -->|28P01| D[Read the secret again]
    D --> E[Try once more]
    E -->|works| C
    E -->|refused| F[Stop and raise an alarm]
```

---

**Q22. Should an application log in as the master user at all?**

No. The master user is there to create other users. An application gets a user of its own with rights on its own tables, so that a stolen password opens one door. For PostgreSQL there is also IAM database authentication: the application uses a token that is valid for 15 minutes in place of a password ([IAM database authentication for MariaDB, MySQL, and PostgreSQL](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.IAMDBAuth.html)). This project has only the master user, because it has no application (`main.tf`). It is the first thing I would add.

---

**Q23. How is the connection encrypted, and which half of it is up to the client?**

The server insists on encryption: `rds.force_ssl` is 1 by default since PostgreSQL 15 ([Using SSL with a PostgreSQL DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html)). Whether the client checks who it talks to is its own business. Many clients prefer encryption and verify nothing, and then somebody in the middle can hold out any certificate. With `verify-full` the client checks the authority and the name.

| Mode of the client | Encrypted | Certificate checked | Name checked |
|---|---|---|---|
| `require` | Yes | No | No |
| `verify-ca` | Yes | Yes | No |
| `verify-full` | Yes | Yes | Yes |

The table follows [SSL Support in libpq](https://www.postgresql.org/docs/16/libpq-ssl.html), for a client that has been given no root certificate in the first row. The test of this project checks both (evidence section 3, block B3).

---

**Q24. What is SCRAM, and why refuse MD5?**

A procedure in which client and server prove to each other that they know the password, without sending it. MD5 in PostgreSQL is older and considered less secure, and RDS accepts both unless told otherwise ([Using SCRAM for PostgreSQL password encryption](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL_Password_Encryption_configuration.html)). One line in the parameter group makes SCRAM a requirement (`docs/design-decisions.md`, decision 4). In a new database that costs nothing. In an old one I would first look for users whose password is still stored with MD5, because the change locks them out.

---

**Q25. How did you prove that the database works, without a client and without showing the password?**

With a small program on an instance inside the network. The VPC has no way out, so nothing could be installed, and the program speaks the protocol of PostgreSQL with what Python brings along. It reads the secret, logs in, asks the server for its version, its user and the encryption of the session, and writes and reads one row. To the outside it gives one line of fixed words and codes (evidence section 3, blocks B1 to B4). The password is never printed and never on a command line (`docs/design-decisions.md`, decision 9).

---

**Q26. Why does the test also try a connection without encryption and a wrong password?**

Because a test that can only pass proves little. A server that accepts everybody would have passed the login too. The open connection was refused with `28000` and the wrong password with `28P01` (evidence section 3, blocks B2 and B5). The order matters: the wrong password was tried only after the right one had worked. Otherwise the refusal could also have come from a wrong user name or a blocked network.

---

## Terraform Patterns

**Q27. In which order does Terraform build this, and where did you have to help?**

From the references in `main.tf`: the VPC first, then subnets and groups, then the subnet group and the parameter group, and the database at the end. The test fixture waits for the database, because its policy names the ARN of the secret, which exists only then. Help was needed in one place: the instance refers neither to the policy of its role nor to the endpoint. `depends_on` in `fixture.tf` says it, which is what that argument is for ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)).

```mermaid
flowchart TD
    V[aws_vpc] --> S[two subnets] --> G[db_subnet_group]
    V --> C[client group] --> R[database group]
    G --> D[aws_db_instance]
    R --> D
    P[db_parameter_group] --> D
    D -->|ARN of the secret| E[endpoint, role policy]
    E -.->|depends_on| I[test instance]
```

---

**Q28. Three ways to set the master password in Terraform. Which one when?**

A plain `password` ends in the state, so never for anything real. A write-only `password_wo` stays out of the state, needs Terraform 1.11, and leaves the rotation to you ([Use temporary write-only arguments](https://developer.hashicorp.com/terraform/language/manage-sensitive-data/write-only)). `manage_master_user_password` leaves everything to RDS. It cannot be combined with the other two ([aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)). I take the third unless something speaks against it, such as a read replica (`docs/design-decisions.md`, decision 1).

---

**Q29. You change `instance_class`, the apply ends well, and nothing happens. Why?**

RDS accepted the change and keeps it for the maintenance window. With `apply_immediately = true` it happens at once, with an interruption ([aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)). It is a trap for pipelines: the job is green and production runs on the old class. `main.tf` does not set the argument, so this project would behave that way too. `docs/troubleshooting.md`, section 6, shows how to see what is waiting.

---

**Q30. Which change of this code would delete the database and create a new one?**

Another `db_username`, another `db_name`, or turning the encryption off: the provider can only replace the instance for these ([instance.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/rds/instance.go)). A plan says so with "must be replaced", and with a database that is the line to look for before anything else. In this lab it would cost an empty database (`main.tf`). In production I want two locks against it. `deletion_protection` makes RDS refuse, whoever asks ([Deleting a DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_DeleteInstance.html)). `prevent_destroy` makes Terraform reject the plan, but only as long as it stands in the code ([lifecycle reference](https://developer.hashicorp.com/terraform/language/meta-arguments/lifecycle)).

---

**Q31. What happens if the state file is lost while the database runs?**

The database runs on and costs money, and Terraform would try to create a second one, which fails because the name is taken. Terraform knows only what its state maps to the code ([Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose)). The way back is an import, or a copy of the state. No password is lost with it and none is exposed, because the state holds none (evidence section 2, block I6). `docs/troubleshooting.md`, section 7, has the commands.

---

**Q32. Why is the test in the same code, and why does a normal plan not show it?**

It is in the same code so that it can be repeated by anybody, with the same network and the same rules. A normal plan does not show it because each of its resources has a `count` that is zero unless `enable_test_fixture` is true (`fixture.tf`). The plan then says 8 to add (`main.tf`), and 15 with the test (evidence section 1, block APPLY). The price is more code to read. The alternative, a machine somebody starts by hand, leaves no trace of what was tested.

---

## Security

**Q33. The earlier code had a password as a default value, in a public repository. What do you do?**

Treat it as known to everybody. First change it wherever it is in use, then remove it from the code, then look for copies: state files, saved plans, other projects that took over the default. Removing the line does not help by itself, because the history keeps it. Rewriting the history helps little, since nobody knows who has already copied it. In this project the variable is gone and RDS makes the password (`docs/troubleshooting.md`, Issues Faced During Implementation). The rule I take from it: a variable for a secret never gets a default.

---

**Q34. What would somebody gain who takes over the test instance?**

The password of the master user, and with it the whole database: the role may read this one secret, and the group lets the machine in. Nothing else of AWS, since the policy names one action and one ARN, and the endpoint allows no more (evidence section 2, block I8). Getting in is hard: no public address, no inbound rule, no key pair (evidence section 2, blocks I4 and I8). In general every client of a database can do what its user can do, and that is the reason for a user with few rights (Q22).

---

**Q35. Is this database compliant?**

That depends on the rule, and I would not say yes from a list of settings. What can be shown: encryption at rest and in transit, no public access, a password that is rotated, access by one group (evidence section 2, blocks I1, I3, I4 and I6). What is missing for most standards: a second zone, longer backups with a restore that was tried, logs of who logged in and what was changed, and a review of who can read the secret. Some of it is in `docs/design-decisions.md`, decisions 6 and 7. The word belongs to the auditor.

---

## Production Readiness

**Q36. What would you change before real data goes in, and in which order?**

Protection against deletion and a final snapshot, because they cost nothing. Then the retention of the backups, and one restore as a test. Then Multi-AZ. Then a user for the application, so that nobody works as the master. Then a class and a storage limit that fit the measured load, and alarms. The decisions with their official pages are in `docs/design-decisions.md`, decisions 5 to 8.

---

**Q37. How would you run this for dev, staging and production?**

One configuration, one state per environment, and different values: the name, the class, the zones, the retention. Today only the name and the user are variables (`variables.tf`), so the others would have to become some. Production belongs into an account of its own. Terraform workspaces also keep one state per copy, but HashiCorp says they are not appropriate where separate credentials and access controls are needed ([State: Workspaces](https://developer.hashicorp.com/terraform/language/state/workspaces)). And the state belongs into a remote backend with locking, before two people work on it (`docs/design-decisions.md`, decision 11).

---

**Q38. How would you turn this into a module, and what would its interface be?**

The database, its groups, the subnet group and the parameter group go in. The VPC stays out, because a database should not own the network it lives in. Inputs: the name, the VPC and the subnets, the class, the storage, and the settings that decide about data, without defaults for the dangerous ones. Outputs: the endpoint, the port, the ID of the client group and the ARN of the secret. The `provider` block stays out as well: a module meant to be shared must not hold one ([Providers Within Modules](https://developer.hashicorp.com/terraform/language/modules/develop/providers)).

```hcl
module "orders_db" {
  source              = "../modules/postgres"
  name                = "<name>"
  vpc_id              = "<vpc-id>"
  subnet_ids          = ["<subnet-id-a>", "<subnet-id-b>"]
  deletion_protection = true
  skip_final_snapshot = false
}
```

This is an example; the repository has no such module folder.

---

## DevOps and Platform Engineering

**Q39. How would you put a change to this project into a pipeline, and what would you watch afterwards?**

Plan and apply as two steps with a review between them, and the apply runs exactly the saved plan ([Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)). For a database the review has one question before all others: is anything replaced or destroyed? A change of the schema does not belong into Terraform; it is a step of its own, with a migration tool and a way back. Afterwards I would put alarms on free storage, on connections, on free memory and on charged CPU credits ([Amazon CloudWatch metrics for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-metrics.html)). `main.tf` declares none of them.

**From Change to Proof**

```mermaid
flowchart TD
    P[Pull request] --> L[plan, saved as a file]
    L --> R{Anything replaced or destroyed?}
    R -->|yes| S[Stop: a person decides]
    R -->|no| A[apply of that file]
    A --> C[Login over TLS works, open connection refused]
```

---

**Q40. Twenty teams want a PostgreSQL database. What does the platform offer, and how does it scale?**

A module with safe defaults, as in Q38, so that a team gets encryption, a private network, a password nobody types and backups without asking for them. Each team gets its own instance or at least its own database and user, reads its own secret and pays its own bill, which the tags make visible (`docs/design-decisions.md`, decision 10). One instance grows by a larger class, and reads can move to replicas ([Working with DB instance read replicas](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_ReadRepl.html)); with the password managed by RDS a replica is not possible, so that choice comes early (Q28). What does not scale is a person who creates databases and hands out passwords.
