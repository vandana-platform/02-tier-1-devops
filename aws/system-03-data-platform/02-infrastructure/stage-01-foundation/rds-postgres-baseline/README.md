# RDS PostgreSQL Baseline

Provisions one private PostgreSQL database on Amazon RDS with a network of its own, a password that RDS makes and keeps in AWS Secrets Manager, and one security group as the only way in, using Terraform as part of the **Data Platform infrastructure**.

The purpose of this project is to demonstrate how a relational database can be provisioned using **Infrastructure as Code (IaC)** without its password in any file and without a way in from the internet, and proven by inspection, by a real login over a verified encrypted connection and by two connections that are refused.

---

## Platform Context

| Field | Value |
|---|---|
| Repository Layer | Tier-1 DevOps Platform Systems |
| Cloud Provider | AWS |
| Platform System | system-03: Data Platform |
| Capability Layer | 02-infrastructure |
| Infrastructure Stage | stage-01-foundation |

This project represents a **foundation-stage relational database capability**. What it leaves out of a production setup is named in `docs/design-decisions.md`, decisions 5, 6, 7 and 11.

---

## Resources Created

| Resource | Description |
|---|---|
| `aws_vpc` | A network of its own, `10.0.0.0/16`, without an internet gateway |
| `aws_subnet` | Two private subnets in two zones |
| `aws_db_subnet_group` | The two subnets, as the place where RDS may put the database |
| `aws_security_group` | Two groups: one for the database, one for whatever may talk to it |
| `aws_db_parameter_group` | One setting: the server accepts SCRAM passwords only |
| `aws_db_instance` | The database: PostgreSQL 16 on a `db.t3.micro`, 20 GiB of encrypted gp3 storage, one zone |

That is eight resources. RDS makes one more thing with the database, the secret that holds its password; it is no resource of this code. A test fixture in `fixture.tf` adds seven, only when `enable_test_fixture` is true: one small instance that logs in, and what it needs to read the password. It proves behavior and is not part of what this project provides (`docs/design-decisions.md`, decision 9).

---

## Prerequisites

| Requirement | Version | Link |
|---|---|---|
| Terraform | `>= 1.5.0` | [Install Terraform](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 | [hashicorp/aws 5.100.0](https://registry.terraform.io/providers/hashicorp/aws/5.100.0) |
| AWS CLI | Version 2, configured with valid credentials | [Install the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |

---

## Project Structure

```
rds-postgres-baseline/
├── versions.tf          # Terraform and provider version constraints
├── provider.tf          # AWS provider configuration and default tags
├── variables.tf         # Input variable definitions, none for a password
├── main.tf              # The network, the two groups, the parameter group and the database
├── fixture.tf           # Test fixture, off by default
├── outputs.tf           # Output values (never the password)
├── certs/               # The public root certificate of RDS in us-east-1, for the test fixture
├── .terraform.lock.hcl  # Provider version and checksums
├── README.md
└── docs/                # Architecture, decisions, setup, troubleshooting, interview, evidence
```

---

## Input Variables

| Variable | Type | Default | Description |
|---|---|---|---|
| `aws_region` | `string` | `us-east-1` | Region of everything. Its zones a and b are used |
| `project_name` | `string` | `tier2-rds-postgres-baseline` | Value of the `Project` tag and the base of every name |
| `db_username` | `string` | `dbadmin` | Name of the master user. It is no secret itself |
| `enable_test_fixture` | `bool` | `false` | Creates the test instance that logs in to the database. Used only to prove behavior |

There is no variable for the password. RDS makes it.

---

## Terraform Workflow

**Initialize**
```bash
terraform init -lockfile=readonly
```

**Review the execution plan**
```bash
terraform plan -var enable_test_fixture=true -out=rds-postgres-baseline-deployment-01.tfplan
```

**Deploy infrastructure**
```bash
terraform apply rds-postgres-baseline-deployment-01.tfplan
```

**Destroy infrastructure**
```bash
terraform destroy -var enable_test_fixture=true
```

> These commands include the test fixture, as deployment-01 did; without the `-var` option only the eight resources of the project are created. The database, its storage and its secret, and with the fixture the endpoint, the instance and its disk, cost money from the apply until the destroy. **The destroy deletes the database, its backups and its password for good**, because no final snapshot is made (`docs/design-decisions.md`, decision 7). The rates and the cleanup are in step 10 of `docs/setup-guide.md`.

---

## Outputs

After a successful `terraform apply`, these values are returned. None holds the password:

| Output | Description |
|---|---|
| `vpc_id` | ID of the VPC |
| `db_instance_id` | Resource ID of the database instance |
| `db_endpoint` | Name and port of the database |
| `db_port` | Port of the database |
| `db_subnet_group_name` | Name of the DB subnet group |
| `db_master_secret_arn` | ARN of the secret in which RDS keeps the password. It holds the AWS account number |

Output of deployment-01, placed by script from the evidence file. The account number is masked, and so is the part of the endpoint that stands for the account and the Region:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
db_endpoint = "tier2-rds-postgres-baseline-db.<DB_ENDPOINT_ID>.us-east-1.rds.amazonaws.com:5432"
db_instance_id = "db-OURGVKG3UPQJNA5N4K325DKWIE"
db_master_secret_arn = "arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:rds!db-799e2e6c-9939-453c-a772-b2a8dcc59049-vdqVBA"
db_port = 5432
db_subnet_group_name = "tier2-rds-postgres-baseline-subnet-group"
vpc_id = "vpc-0603ee06964e59be2"
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## Verification Results

From deployment-01, made with the test fixture on and recorded in `docs/evidence/rds-postgres-baseline-deployment-01.txt`.

| Check | Result | Evidence |
|---|---|---|
| Apply of the saved plan: 15 added, 8 of the project and 7 of the test fixture | Done | Section 1, block APPLY |
| I1: the database is available, encrypted, in one zone, not public, with one day of backups | PASS | Section 2, block I1 |
| I2: the subnet group holds both private subnets, in two zones | PASS | Section 2, block I2 |
| I3: the parameter group accepts SCRAM passwords only, and `rds.force_ssl` is 1 | PASS | Section 2, block I3 |
| I4: the database takes port 5432 from the client group only and has no outbound rule | PASS | Section 2, block I4 |
| I5: the VPC has no internet gateway, and its one route is the local one | PASS | Section 2, block I5 |
| I6: neither the plan nor the state, also after a refresh, holds a password | PASS | Section 2, block I6 |
| I7: every resource that takes tags carries them | PASS | Section 2, block I7 |
| I8: the fixture has no public address and no key pair, and may read this one secret only | PASS | Section 2, block I8 |
| I9: a second plan says No changes | PASS | Section 2, block I9 |
| B1: from the instance, the name of the database leads to an address inside the VPC, and port 5432 answers | PASS | Section 3, block B1 |
| B2: a connection without encryption is refused | PASS | Section 3, block B2 |
| B3: an encrypted connection starts, and the certificate and the name of the server are verified | PASS | Section 3, block B3 |
| B4: the login with the password RDS keeps succeeds, and the database answers queries | PASS | Section 3, block B4 |
| B5: a wrong password is refused | PASS | Section 3, block B5 |
| Destroy: the same 15 destroyed | Done | Section 4, block DESTROY |
| Cleanup: the database, its snapshot, its backup and its secret are absent, and so is the rest | PASS | Section 4, block CLEANUP |

The console view of the same resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

---

## Troubleshooting

**A client gets no answer from the database**

The client does not carry the client security group, or it is outside the VPC. See section 3 of `docs/troubleshooting.md`.

**The server says that there is no entry for the host, SSL off**

The client did not ask for encryption, and this server refuses that. See section 4 of `docs/troubleshooting.md`.

**A password stood in the public code**

Found in this build, before the deployment. See Issues Faced During Implementation in `docs/troubleshooting.md`.

---

## Learning Outcomes

- Letting RDS make and keep the password, so that no code, plan, state or person has to
- Opening a database to a security group and not to an address range, in a network without a way to the internet
- Proving encryption in transit from both sides: a verified connection that works and an open one that is refused
- Naming what a lab leaves out: a second zone, longer backups, a final snapshot and protection against deletion
