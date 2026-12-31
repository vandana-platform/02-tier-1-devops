# Troubleshooting: RDS PostgreSQL Baseline

Sections 1 to 7 are known failure scenarios: how AWS and Terraform are documented to fail for what this module creates, each with the official page it comes from. None of them occurred in this build. The last section, Issues Faced During Implementation, holds only what really happened while this module was built.

---

## 1. Terraform Initialization Errors

### Terraform is older than `versions.tf` allows

**Source:** [terraform block reference](https://developer.hashicorp.com/terraform/language/block/terraform)

**Symptom:** Terraform prints an error about the required version and exits without taking any action. The page gives no fixed message, so none is shown.

**Cause:** the installed Terraform does not meet `required_version = ">= 1.5.0"` in `versions.tf`.

**Fix:**
```bash
terraform version
```
Install Terraform 1.5.0 or later, then run `terraform init -lockfile=readonly` again. Do not lower the constraint.

---

### The provider does not match the lock file

**Source:** [terraform init](https://developer.hashicorp.com/terraform/cli/commands/init), [Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)

**Symptom:** `terraform init -lockfile=readonly` stops with an error. The official pages give no fixed message for this case, so none is shown.

**Cause:** with `-lockfile=readonly`, Terraform does not change `.terraform.lock.hcl` and checks what it installs against the checksums recorded there. If none of them matches, it returns an error.

**Fix:**
1. Find out why it differs before changing anything:
   ```bash
   git status --short .terraform.lock.hcl versions.tf
   git diff -- .terraform.lock.hcl versions.tf
   ```
2. Only if a provider upgrade is intended, upgrade as a change of its own and review the new lock file:
   ```bash
   terraform init -upgrade
   git diff -- .terraform.lock.hcl
   ```

---

## 2. Creating the Database

### `DBInstanceAlreadyExists`

**Source:** [CreateDBInstance](https://docs.aws.amazon.com/AmazonRDS/latest/APIReference/API_CreateDBInstance.html), [import block reference](https://developer.hashicorp.com/terraform/language/block/import)

**Symptom:**

```
DBInstanceAlreadyExists
```

**Cause:** the account already has a DB instance with this identifier in the Region. It can come from a second copy of this project, or from an apply whose state was lost.

**Fix:** see whose it is. If it belongs to this project, bring it into the state (section 7). If it belongs to a second copy, plan with another name:
```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].{Created:InstanceCreateTime,State:DBInstanceStatus,Tags:TagList}' --output json
terraform plan -var="project_name=<another-name>" -out=rds-postgres-baseline-deployment-01.tfplan
```

---

### `DBSubnetGroupDoesNotCoverEnoughAZs`

**Source:** [CreateDBInstance](https://docs.aws.amazon.com/AmazonRDS/latest/APIReference/API_CreateDBInstance.html), [Working with a DB instance in a VPC](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_VPC.WorkingWithRDSInstanceinaVPC.html)

**Symptom:**

```
DBSubnetGroupDoesNotCoverEnoughAZs
```

**Cause:** the subnets of the group lie in one zone. RDS wants at least two, also for a database in one zone (`docs/design-decisions.md`, decision 2). In this code it happens only after a change of `availability_zone` in `main.tf`.

**Fix:** give the two subnets different zones, then look at the result:
```bash
aws rds describe-db-subnet-groups --db-subnet-group-name tier2-rds-postgres-baseline-subnet-group --query 'DBSubnetGroups[0].Subnets[].SubnetAvailabilityZone.Name' --output json
```

---

### `InsufficientDBInstanceCapacity`

**Source:** [Troubleshooting for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Troubleshooting.html), [CreateDBInstance](https://docs.aws.amazon.com/AmazonRDS/latest/APIReference/API_CreateDBInstance.html)

**Symptom:**

```
InsufficientDBInstanceCapacity
```

**Cause:** AWS has no room for this class in the requested zone at the moment. This code names no zone for the database, so RDS picks one of the two in the subnet group.

**Fix:** see where the class is offered, then try again later or with another class in `main.tf`:
```bash
aws rds describe-orderable-db-instance-options --engine postgres --engine-version 16 --db-instance-class db.t3.micro --query 'OrderableDBInstanceOptions[].AvailabilityZones[].Name' --output text
```

---

### The service-linked role cannot be created

**Source:** [Using service-linked roles for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.IAM.ServiceLinkedRoles.html)

**Symptom:**

```
Unable to create the resource. Verify that you have permission to create service linked role. Otherwise wait and try again later.
```

**Cause:** RDS works in an account through a role of its own, which it creates with the first DB instance. The identity that runs Terraform may not create it, or the role was created a moment ago.

**Fix:** see whether the role is there. If it is not, give the identity the permission `iam:CreateServiceLinkedRole` for `rds.amazonaws.com`, as the page shows, and apply again:
```bash
aws iam get-role --role-name AWSServiceRoleForRDS --query Role.RoleName --output text
```

---

## 3. Reaching the Database

### The connection times out

**Source:** [Troubleshooting connections to your RDS for PostgreSQL instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_ConnectToPostgreSQLInstance.Troubleshooting.html), [Troubleshooting for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Troubleshooting.html)

**Symptom:**

```
Could not connect to server: Connection timed out.
```

**Cause:** the packets do not arrive. With this project there are two usual reasons: the client does not carry the group `tier2-rds-postgres-baseline-client-sg`, or it is outside the VPC. The pages also name public access as a fix. That is not one here: the VPC has no internet gateway, on purpose (`docs/design-decisions.md`, decision 2).

**Fix:** attach the client group to the machine that must connect, in this VPC. First see which groups it carries, then test the port from that machine. RDS does not answer to `ping`:
```bash
aws ec2 describe-instances --instance-ids <instance-id> --query 'Reservations[].Instances[].[VpcId,SecurityGroups[].GroupName]' --output json
nc -zv <db-endpoint-name> 5432
```

---

### The database does not exist

**Source:** [Troubleshooting connections to your RDS for PostgreSQL instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/USER_ConnectToPostgreSQLInstance.Troubleshooting.html)

**Symptom:** the page shows the message with `name` in the place of the database's name:

```
FATAL: database name does not exist
```

**Cause:** the client named another database, or none, and then many clients use the name of the user. The first database of this project is called `appdb` (`main.tf`).

**Fix:** name the database in the connection. To read its name:
```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].DBName' --output text
```

---

## 4. Encryption and Login

### No entry for the host, SSL off

**Source:** [Using SSL with a PostgreSQL DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html)

**Symptom:** the page shows the message below. The test fixture got the code of this refusal, `28000`, because check B2 provoked it on purpose (evidence section 3, block B2). It was not a fault of the build:

```
psql: error: FATAL: no pg_hba.conf entry for host "w.x.y.z", user "testuser", database "testDB", SSL off
```

**Cause:** the client asked for a connection without encryption, and `rds.force_ssl` is 1. The message speaks of a file nobody can edit on RDS; the last two words are the ones that matter.

**Fix:** let the client ask for encryption and verify the server, for example with these two lines in the environment of `psql`:
```bash
export PGSSLMODE=verify-full
export PGSSLROOTCERT=certs/rds-ca-rsa2048-g1-us-east-1.crt
```
Do not set `rds.force_ssl` to 0.

---

### The certificate cannot be verified

**Source:** [Using SSL/TLS to encrypt a connection to a DB instance or cluster](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/UsingWithRDS.SSL.html), [Using SSL with a PostgreSQL DB instance](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL.Concepts.General.SSL.html)

**Symptom:** a client with `sslmode=verify-ca` or `verify-full` refuses the server. The pages give no fixed message, so none is shown.

**Cause:** the client does not have the root certificate that signed the server's one, or it connects by an address and not by the name of the endpoint. The certificate in `certs/` is for `us-east-1` only.

**Fix:** see which authority signed the certificate and use the bundle of your Region from the first page. Always connect by the name of the endpoint:
```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].CACertificateIdentifier' --output text
```

---

### An old driver cannot log in

**Source:** [Using SCRAM for PostgreSQL password encryption](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/PostgreSQL_Password_Encryption_configuration.html)

**Symptom:** a client fails at the login, while another one works with the same password. The page gives no fixed message, so none is shown.

**Cause:** the server accepts SCRAM only (`docs/design-decisions.md`, decision 4), and the client's library does not know it. JDBC before 42.2.0 is the example of the page. A user whose password was stored with MD5 cannot log in either.

**Fix:** update the library of the client. Do not go back to `md5+scram`. To see that the setting is there on purpose:
```bash
aws rds describe-db-parameters --db-parameter-group-name tier2-rds-postgres-baseline-pg --source user --query 'Parameters[].[ParameterName,ParameterValue]' --output text
```

---

### The password worked yesterday and is refused today

**Source:** [Password management with Amazon RDS and AWS Secrets Manager](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-secrets-manager.html), [PostgreSQL Error Codes](https://www.postgresql.org/docs/16/errcodes-appendix.html)

**Symptom:** the server refuses the login with the code for a wrong password. The test fixture got this code because check B5 provoked it on purpose (evidence section 3, block B5):

```
28P01
```

**Cause:** RDS changes the password every seven days by default. The client keeps the old one, in its configuration or in its memory.

**Fix:** let the client read the secret again whenever a login is refused, and store no copy. To see when the password was changed last, without seeing it:
```bash
aws secretsmanager describe-secret --secret-id "$(terraform output -raw db_master_secret_arn)" --query '{Rotation:RotationEnabled,LastRotated:LastRotatedDate,Next:NextRotationDate}' --output json
```

---

## 5. Reading the Password

### `AccessDeniedException`

**Source:** [Troubleshooting AWS Secrets Manager](https://docs.aws.amazon.com/secretsmanager/latest/userguide/troubleshoot.html)

**Symptom:** the page calls it "Access denied", and the code of the error is this one:

```
AccessDeniedException
```

**Cause:** no policy allows the caller to read this secret, or the policy of the VPC endpoint does not. An application needs `secretsmanager:GetSecretValue` on the ARN of the secret. The ARN is new with every new database.

**Fix:** take the ARN from the output and put it into the policy of the application's role, not a `*`. To see who asks:
```bash
aws sts get-caller-identity --query Arn --output text | sed -E 's/[0-9]{12}/<AWS_ACCOUNT_ID>/'
```

---

### AWS Secrets Manager does not answer inside the VPC

**Source:** [Access an AWS service using an interface VPC endpoint](https://docs.aws.amazon.com/vpc/latest/privatelink/create-interface-endpoint.html), [Using an AWS Secrets Manager VPC endpoint](https://docs.aws.amazon.com/secretsmanager/latest/userguide/vpc-endpoint-overview.html)

**Symptom:** a program in this VPC waits for the secret and gets no answer. There is no message from AWS, because the request never arrives.

**Cause:** the VPC has no way to the internet, and the project itself declares no endpoint; the one in `fixture.tf` exists only for the test. With an endpoint, the cause is its security group, which must let HTTPS in, or a VPC without DNS host names and DNS resolution.

**Fix:** give the application's subnets an interface endpoint for AWS Secrets Manager. To see what is there:
```bash
aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values="$(terraform output -raw vpc_id)" --query 'VpcEndpoints[].{Service:ServiceName,State:State,PrivateName:PrivateDnsEnabled,Groups:Groups[].GroupName}' --output json
```

---

## 6. Changing and Running the Database

### A change was applied, and nothing happened

**Source:** [aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)

**Symptom:** `terraform apply` ends well, and the database still has its old class or storage. There is no error message.

**Cause:** many changes of a DB instance wait for the next maintenance window. Terraform reports them as done, because RDS accepted them.

**Fix:** see what waits. To have it at once, set `apply_immediately = true` in `main.tf`, and expect a short interruption where the change needs a restart:
```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].PendingModifiedValues' --output json
```

---

### A parameter was changed and has no effect

**Source:** [Troubleshooting for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Troubleshooting.html)

**Symptom:** the parameter group shows the new value, and the server behaves as before. There is no error message.

**Cause:** a dynamic parameter takes effect at once, a static one only after a reboot of the DB instance.

**Fix:** see whether a reboot is pending. **The reboot interrupts every connection:**
```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].DBParameterGroups[].[DBParameterGroupName,ParameterApplyStatus]' --output text
aws rds reboot-db-instance --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstance.DBInstanceStatus' --output text
```

---

### The status is `storage-full`

**Source:** [Troubleshooting for Amazon RDS](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/CHAP_Troubleshooting.html)

**Symptom:** the database may no longer be available, and its status reads:

```
storage-full
```

**Cause:** the 20 GiB are used up. The code sets no limit up to which the storage may grow by itself, so it does not grow (`docs/design-decisions.md`, decision 5).

**Fix:** raise `allocated_storage` in `main.tf`, and set `max_allocated_storage`, so that it does not happen again. Then apply at once, not in the next window:
```hcl
allocated_storage     = 40
max_allocated_storage = 100
apply_immediately     = true
```

---

## 7. Destroy and State

### `InvalidDBInstanceState`

**Source:** [DeleteDBInstance](https://docs.aws.amazon.com/AmazonRDS/latest/APIReference/API_DeleteDBInstance.html), [Viewing instance status](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/accessing-monitoring.html)

**Symptom:**

```
InvalidDBInstanceState
```

**Cause:** the database is in a state in which RDS does not delete it, for example because an apply was interrupted while it was still being created.

**Fix:** wait until the status is `available`, then destroy again. The resources that are left cost money until then:
```bash
aws rds wait db-instance-available --db-instance-identifier tier2-rds-postgres-baseline-db
terraform destroy -var enable_test_fixture=true
```

---

### The database exists and the state does not list it

**Source:** [Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose), [aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)

**Symptom:** a plan wants to create a database that is already there. There is no error message until the apply.

**Cause:** the state file was lost, or an apply was ended from outside while AWS was making the resource. Terraform knows only what its state maps to the code. The database costs money until it is deleted.

**Fix:** import it by its identifier, and the other resources by theirs, then plan again:
```hcl
import {
  to = aws_db_instance.main
  id = "tier2-rds-postgres-baseline-db"
}
```

---

## Issues Faced During Implementation

*This section documents real issues encountered while building this module as a personal reference.*

The apply, the inspections, the behavior checks, the destroy and the cleanup of deployment-01 ran without an error (`docs/evidence/rds-postgres-baseline-deployment-01.txt`, sections 1 to 4). The four issues below were found on review of the earlier code before the deployment. They can be read in the history of this folder. The console view of the running resources is in step 7 of `docs/setup-guide.md`, Via AWS Console.

### A password stood in the public code

**Symptom:** on review, `variables.tf` had a variable for the password of the master user with a literal default. Anybody could read it in this repository, and Terraform would also have written it into the state in plain text.

**Cause:** the variable was marked `sensitive`. That hides a value on the screen and does not keep it out of the code or the state.

**Fix:** the variable is gone, and RDS makes the password (`docs/design-decisions.md`, decision 1). The old value is still in the history of the repository. It counts as known to everybody and must not be used anywhere; wherever it was in use, it has to be changed. In deployment-01 neither the plan nor the state held a password (evidence section 2, block I6). The command below must print nothing:

```bash
grep -nE '^variable .*(password|secret)' variables.tf
```

---

### The database was open to the whole network

**Symptom:** the security group of the database let in the address range of the whole VPC on port 5432, and allowed every connection out to everywhere.

**Cause:** why the rules were written so wide is not on record. Nothing in the project needed them.

**Fix:** the database now accepts one security group and has no outbound rule (`docs/design-decisions.md`, decision 3). In deployment-01 the rules read back so (evidence section 2, block I4).

```bash
aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-rds-postgres-baseline-rds-sg --query 'SecurityGroups[].{In:IpPermissions[].UserIdGroupPairs[].GroupId,Ranges:IpPermissions[].IpRanges[],Out:IpPermissionsEgress}' --output json
```

---

### The storage was not encrypted

**Symptom:** the code did not mention encryption, and RDS does not encrypt a DB instance unless it is asked to ([CreateDBInstance](https://docs.aws.amazon.com/AmazonRDS/latest/APIReference/API_CreateDBInstance.html)).

**Cause:** a default was relied on that is the other way round. It cannot be corrected later on a running database.

**Fix:** `main.tf` now sets `storage_encrypted = true` (`docs/design-decisions.md`, decision 5). In deployment-01 the storage was encrypted with the AWS managed key (evidence section 2, block I1).

```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].StorageEncrypted' --output text
```

---

### The tags and the version floor did not follow the repository's convention

**Symptom:** each resource set the tag `Project` for itself, and none had `Tier` or `ManagedBy`. `versions.tf` allowed Terraform from 1.0, while the other projects ask for 1.5.0.

**Cause:** why this was left so is not on record.

**Fix:** the three common tags now come from `default_tags` in `provider.tf` (`docs/design-decisions.md`, decision 10), and the version floor is `>= 1.5.0` (`docs/design-decisions.md`, decision 11). In deployment-01 every resource that takes tags carried them (evidence section 2, block I7).

```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].TagList' --output json
```
