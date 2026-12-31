# Setup Guide: RDS PostgreSQL Baseline

Step-by-step instructions to deploy, verify, and tear down the RDS PostgreSQL Baseline using Terraform.

This module provisions one private PostgreSQL database on Amazon RDS with a network of its own. It demonstrates how a database can be created without its password in any file, opened to one security group only, and proven by a real login, as part of the Data Platform. The test fixture is on in this guide: one small instance that logs in to the database.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/rds-postgres-baseline-deployment-01.txt` and followed by its source. The account ID is masked as `<AWS_ACCOUNT_ID>`, also inside each ARN, and `<DB_ENDPOINT_ID>` stands for the part of the endpoint that belongs to the account and the Region. No command printed the password, and no private address was written. Resource IDs, the name of the secret and the minor version are shown as they were and will differ in your account, and so can the image, because the code picks the newest one. The deployment's scripts added `-input=false` and `-no-color` to the plan and the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The variables such as `$DB`, the lookups that fill them, the `grep` line, the two `jq` commands of step 7, which stand for a check the deployment's script made itself, and the commands that confirm the cleanup in step 10 are this guide's way to the same reads; nobody ran them in this form in deployment-01.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| Provider | AWS `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| `jq` | For the check of the plan and the state in step 7 |
| Permissions | In Amazon RDS: create, describe, tag, modify and delete a DB instance, a DB subnet group and a DB parameter group. In AWS Secrets Manager: create, tag, describe and list a secret; reading its value is not needed. In AWS KMS: describe the keys and use those for RDS and Amazon EBS. In Amazon EC2: create, describe, tag and delete a VPC, subnets, security groups and an interface endpoint; describe route tables, internet gateways, network interfaces and images; launch, tag and terminate an instance and read its console output. In IAM: create, read, tag and delete a role with an inline policy and an instance profile, and pass this one role to Amazon EC2. In an account that never used RDS also: create the service-linked role of RDS |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-03-data-platform/02-infrastructure/stage-01-foundation/rds-postgres-baseline
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active, then see which version PostgreSQL 16 means today:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
aws rds describe-db-engine-versions --engine postgres --engine-version 16 --default-only --query 'DBEngineVersions[].EngineVersion' --output json
```

> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat. Use a named profile; do not export access keys into the shell.

---

## 3. Initialize Terraform

Downloads the provider at the version the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 1, block VERSIONS.*
<!-- /evidence -->

---

## 4. Validate the Configuration

Checks formatting, syntax and internal consistency. The validation does not contact AWS ([terraform validate](https://developer.hashicorp.com/terraform/cli/commands/validate)):

```bash
terraform fmt -check
terraform validate
```

---

## 5. Review the Execution Plan

Saves the plan to a file, so that what you review is exactly what is applied. The option switches the test fixture on:

```bash
terraform plan -var enable_test_fixture=true -out=rds-postgres-baseline-deployment-01.tfplan
terraform show -no-color rds-postgres-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **15 to add**: the eight resources of the project and the seven of the test fixture. Without the option the plan says 8 to add. Before you go on, read the plan in full with `terraform show rds-postgres-baseline-deployment-01.tfplan`: the class and the storage of the database, `publicly_accessible`, every rule of the four security groups, the one action of the policy, and the image ID.

> The plan does not hold the password, because Terraform never gets it (`docs/design-decisions.md`, decision 1). It holds the account number and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because it takes the plan file as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). **From here on it costs money.**

```bash
terraform apply rds-postgres-baseline-deployment-01.tfplan
```

Expected output of the apply:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color rds-postgres-baseline-deployment-01.tfplan
Apply complete! Resources: 15 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 15, from terraform state list; the data source is left out:
  aws_db_instance.main
  aws_db_parameter_group.main
  aws_db_subnet_group.main
  aws_iam_instance_profile.fixture[0]
  aws_iam_role.fixture[0]
  aws_iam_role_policy.fixture[0]
  aws_instance.fixture[0]
  aws_security_group.client
  aws_security_group.endpoint[0]
  aws_security_group.fixture[0]
  aws_security_group.rds
  aws_subnet.private_a
  aws_subnet.private_b
  aws_vpc.main
  aws_vpc_endpoint.secretsmanager[0]
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

The database takes most of the time. The provider waits up to 40 minutes for it by default ([aws_db_instance](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/db_instance)), so do not close the terminal when nothing seems to happen.

> If the apply fails or is interrupted, some resources can already exist. Run `terraform destroy -var enable_test_fixture=true` to remove what the state lists. A database that AWS is still creating cannot be deleted yet; section 7 of `docs/troubleshooting.md` says what to do then.

---

## 7. Verify the Database and Its Network in AWS

The password is in AWS Secrets Manager and nowhere else. **No command of this guide prints it.** Three things handle it: RDS, which makes it and changes it every seven days; the program of the test instance, which reads it under its own role and holds it in memory; and whoever asks for it with the right permission. Terraform is not among them: for this database the provider gets the ARN of the secret and does not ask for its value ([instance.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/rds/instance.go)). `aws secretsmanager get-secret-value` without a `--query` prints it to the screen, where a terminal log, a recording or a colleague can keep it. To check this project you do not need to see it.

### Via AWS CLI

Set the values the commands of this guide need, then read the database and the name of its key:

```bash
P=tier2-rds-postgres-baseline
DB=$P-db
VPC=$(terraform output -raw vpc_id)
aws rds describe-db-instances --db-instance-identifier "$DB" --query 'DBInstances[0].{Name:DBInstanceIdentifier,State:DBInstanceStatus,Version:EngineVersion,Class:DBInstanceClass,StorageType:StorageType,StorageGiB:AllocatedStorage,Encrypted:StorageEncrypted,Public:PubliclyAccessible,MultiAZ:MultiAZ,BackupDays:BackupRetentionPeriod,ParameterGroups:DBParameterGroups[].[DBParameterGroupName,ParameterApplyStatus]}' --output json
KEY=$(aws rds describe-db-instances --db-instance-identifier "$DB" --query 'DBInstances[0].KmsKeyId' --output text)
aws kms list-aliases --key-id "$KEY" --query 'Aliases[].AliasName' --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I1 -->
```text
$ aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].{Name:DBInstanceIdentifier,State:DBInstanceStatus,Engine:Engine,Version:EngineVersion,Class:DBInstanceClass,StorageType:StorageType,StorageGiB:AllocatedStorage,Encrypted:StorageEncrypted,Public:PubliclyAccessible,MultiAZ:MultiAZ,Zone:AvailabilityZone,Database:DBName,User:MasterUsername,Port:Endpoint.Port,BackupDays:BackupRetentionPeriod,DeletionProtection:DeletionProtection,MinorUpgrades:AutoMinorVersionUpgrade,ServerCertificate:CACertificateIdentifier,ParameterGroups:DBParameterGroups[].[DBParameterGroupName,ParameterApplyStatus],SecurityGroups:VpcSecurityGroups[].VpcSecurityGroupId}' --output json
{
    "Name": "tier2-rds-postgres-baseline-db",
    "State": "available",
    "Engine": "postgres",
    "Version": "16.16",
    "Class": "db.t3.micro",
    "StorageType": "gp3",
    "StorageGiB": 20,
    "Encrypted": true,
    "Public": false,
    "MultiAZ": false,
    "Zone": "us-east-1b",
    "Database": "appdb",
    "User": "dbadmin",
    "Port": 5432,
    "BackupDays": 1,
    "DeletionProtection": false,
    "MinorUpgrades": true,
    "ServerCertificate": "rds-ca-rsa2048-g1",
    "ParameterGroups": [
        [
            "tier2-rds-postgres-baseline-pg",
            "in-sync"
        ]
    ],
    "SecurityGroups": [
        "sg-09d00f66051d7eec8"
    ]
}
the key of the storage, read by its ID, has the alias: alias/aws/rds
result of I1: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The subnet group. It must hold two subnets in two zones:

```bash
aws rds describe-db-subnet-groups --db-subnet-group-name "$P-subnet-group" --query 'DBSubnetGroups[0].{Name:DBSubnetGroupName,Vpc:VpcId,State:SubnetGroupStatus,Subnets:sort_by(Subnets,&SubnetAvailabilityZone.Name)[].[SubnetIdentifier,SubnetAvailabilityZone.Name]}' --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I2 -->
```text
$ aws rds describe-db-subnet-groups --db-subnet-group-name tier2-rds-postgres-baseline-subnet-group --query 'DBSubnetGroups[0].{Name:DBSubnetGroupName,Vpc:VpcId,State:SubnetGroupStatus,Subnets:sort_by(Subnets,&SubnetAvailabilityZone.Name)[].[SubnetIdentifier,SubnetAvailabilityZone.Name]}' --output json
{
    "Name": "tier2-rds-postgres-baseline-subnet-group",
    "Vpc": "vpc-0603ee06964e59be2",
    "State": "Complete",
    "Subnets": [
        [
            "subnet-056d61ab0ce6faeaf",
            "us-east-1a"
        ],
        [
            "subnet-041f0ee43a49b891b",
            "us-east-1b"
        ]
    ]
}
result of I2: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The parameter group: first what this project sets, then the default it relies on (`docs/design-decisions.md`, decision 4):

```bash
aws rds describe-db-parameters --db-parameter-group-name "$P-pg" --source user --query 'Parameters[].[ParameterName,ParameterValue]' --output json
aws rds describe-db-parameters --db-parameter-group-name "$P-pg" --query "Parameters[?ParameterName=='rds.force_ssl'||ParameterName=='password_encryption'].{Name:ParameterName,Value:ParameterValue,Source:Source}" --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I3 -->
```text
$ aws rds describe-db-parameters --db-parameter-group-name tier2-rds-postgres-baseline-pg --source user --query 'Parameters[].[ParameterName,ParameterValue]' --output json
[
    [
        "rds.accepted_password_auth_method",
        "scram"
    ]
]
$ aws rds describe-db-parameters --db-parameter-group-name tier2-rds-postgres-baseline-pg --query "Parameters[?ParameterName=='rds.force_ssl'||ParameterName=='password_encryption'].{Name:ParameterName,Value:ParameterValue,Source:Source}" --output json
[
    {
        "Name": "password_encryption",
        "Value": null,
        "Source": "system"
    },
    {
        "Name": "rds.force_ssl",
        "Value": "1",
        "Source": "system"
    }
]
a value null means that AWS names no value for it: the default of PostgreSQL holds
result of I3: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The four security groups of the VPC, the default one left out. Read each source and each destination (`docs/design-decisions.md`, decision 3):

```bash
aws ec2 describe-security-groups --filters Name=vpc-id,Values="$VPC" Name=group-name,Values="$P-*" --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I4 -->
```text
$ aws ec2 describe-security-groups --group-ids sg-09d00f66051d7eec8 --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
[
    {
        "Group": "sg-09d00f66051d7eec8",
        "Name": "tier2-rds-postgres-baseline-rds-sg",
        "Vpc": "vpc-0603ee06964e59be2",
        "Inbound": [
            {
                "Protocol": "tcp",
                "From": 5432,
                "To": 5432,
                "Ranges": [],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": [
                    "sg-096585e4a9af93130"
                ]
            }
        ],
        "Outbound": []
    }
]
$ aws ec2 describe-security-groups --group-ids sg-096585e4a9af93130 --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
[
    {
        "Group": "sg-096585e4a9af93130",
        "Name": "tier2-rds-postgres-baseline-client-sg",
        "Vpc": "vpc-0603ee06964e59be2",
        "Inbound": [],
        "Outbound": [
            {
                "Protocol": "tcp",
                "From": 5432,
                "To": 5432,
                "Ranges": [
                    "10.0.0.0/16"
                ],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": []
            }
        ]
    }
]
$ aws ec2 describe-security-groups --group-ids sg-0a1d8fddad24d6ee5 --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
[
    {
        "Group": "sg-0a1d8fddad24d6ee5",
        "Name": "tier2-rds-postgres-baseline-endpoint-sg",
        "Vpc": "vpc-0603ee06964e59be2",
        "Inbound": [
            {
                "Protocol": "tcp",
                "From": 443,
                "To": 443,
                "Ranges": [],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": [
                    "sg-08b05793f7571fc19"
                ]
            }
        ],
        "Outbound": []
    }
]
$ aws ec2 describe-security-groups --group-ids sg-08b05793f7571fc19 --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
[
    {
        "Group": "sg-08b05793f7571fc19",
        "Name": "tier2-rds-postgres-baseline-fixture-sg",
        "Vpc": "vpc-0603ee06964e59be2",
        "Inbound": [],
        "Outbound": [
            {
                "Protocol": "tcp",
                "From": 443,
                "To": 443,
                "Ranges": [
                    "10.0.0.0/16"
                ],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": []
            }
        ]
    }
]
read in this order: the database, its clients, the endpoint, the test fixture. That a machine outside the client group is refused is read from these rules; no second instance tried it
result of I4: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

That there is no way to the internet: no gateway, and one route table with the local route only:

```bash
aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values="$VPC" --query 'InternetGateways[].InternetGatewayId' --output json
aws ec2 describe-route-tables --filters Name=vpc-id,Values="$VPC" --query 'RouteTables[].{Table:RouteTableId,Main:Associations[].Main,Routes:Routes[].[DestinationCidrBlock,GatewayId]}' --output json
aws ec2 describe-vpcs --vpc-ids "$VPC" --query 'Vpcs[].{Vpc:VpcId,Range:CidrBlock,Default:IsDefault}' --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I5 -->
```text
$ aws ec2 describe-internet-gateways --filters Name=attachment.vpc-id,Values=vpc-0603ee06964e59be2 --query 'InternetGateways[].InternetGatewayId' --output json
[]
$ aws ec2 describe-route-tables --filters Name=vpc-id,Values=vpc-0603ee06964e59be2 --query 'RouteTables[].{Table:RouteTableId,Main:Associations[].Main,Routes:Routes[].[DestinationCidrBlock,GatewayId]}' --output json
[
    {
        "Table": "rtb-080a7a8733738dc65",
        "Main": [
            true
        ],
        "Routes": [
            [
                "10.0.0.0/16",
                "local"
            ]
        ]
    }
]
$ aws ec2 describe-vpcs --vpc-ids vpc-0603ee06964e59be2 --query 'Vpcs[].{Vpc:VpcId,Range:CidrBlock,Default:IsDefault}' --output json
[
    {
        "Vpc": "vpc-0603ee06964e59be2",
        "Range": "10.0.0.0/16",
        "Default": false
    }
]
result of I5: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

That neither the plan nor the state holds a password, and that RDS owns the secret that does. The first two commands print `true` for a field that is empty and `false` for one that is not, and never the content:

```bash
terraform show -json rds-postgres-baseline-deployment-01.tfplan | jq -c '[.. | objects | select(.type? == "aws_db_instance") | (.values // .change.after // empty) | {password, password_wo} | map_values(. == null or . == "")] | unique'
jq -c '[.resources[] | select(.type == "aws_db_instance") | .instances[].attributes | {password, password_wo} | map_values(. == null or . == "")] | unique' terraform.tfstate
aws secretsmanager describe-secret --secret-id "$(terraform output -raw db_master_secret_arn)" --query '{Owner:OwningService,Rotation:RotationEnabled,EveryDays:RotationRules.AutomaticallyAfterDays,ScheduledForDeletion:DeletedDate}' --output json
```

Each of the first two must answer with one entry in which both fields are `true`. The deployment's script looked at more fields, and at the state after a refresh as well:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I6 -->
```text
each line names a field and says empty or not empty; no value was printed or compared
$ terraform show -json rds-postgres-baseline-deployment-01.tfplan
  the saved plan, resources of the type random_password: 0
  the saved plan, resources of the type aws_db_instance: 1
  the saved plan, field manage_master_user_password: true
  the saved plan, field password: empty
  the saved plan, field password_wo: empty
  the saved plan, other text fields whose name holds password, secret_string or secret_binary and that are not empty: none
read of the state file terraform.tfstate
  the state, resources of the type random_password: 0
  the state, resources of the type aws_db_instance: 1
  the state, field manage_master_user_password: true
  the state, field password: empty
  the state, field password_wo: empty
  the state, other text fields whose name holds password, secret_string or secret_binary and that are not empty: none
$ terraform show -json rds-postgres-baseline-deployment-01-refresh.tfplan
  this second plan, of check I9, read every resource again
  the refreshed state, resources of the type random_password: 0
  the refreshed state, resources of the type aws_db_instance: 1
  the refreshed state, field manage_master_user_password: true
  the refreshed state, field password: empty
  the refreshed state, field password_wo: empty
  the refreshed state, other text fields whose name holds password, secret_string or secret_binary and that are not empty: none
$ aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[0].MasterUserSecret.SecretStatus' --output json
"active"
$ aws secretsmanager describe-secret --secret-id 'arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:rds!db-799e2e6c-9939-453c-a772-b2a8dcc59049-vdqVBA' --query '{Owner:OwningService,Rotation:RotationEnabled,EveryDays:RotationRules.AutomaticallyAfterDays,ScheduledForDeletion:DeletedDate}' --output json
{
    "Owner": "rds",
    "Rotation": true,
    "EveryDays": 7,
    "ScheduledForDeletion": null
}
result of I6: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I6.*
<!-- /evidence -->

The tags. RDS lists them by ARN, Amazon EC2 by resource ID, IAM by name. One call of each kind; the evidence holds one for every resource:

```bash
DB_ARN=$(aws rds describe-db-instances --db-instance-identifier "$DB" --query 'DBInstances[0].DBInstanceArn' --output text)
aws rds list-tags-for-resource --resource-name "$DB_ARN" --query 'sort_by(TagList,&Key)[].[Key,Value]' --output json
aws ec2 describe-tags --filters Name=resource-id,Values="$VPC" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws iam list-role-tags --role-name "$P-fixture-role" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws iam list-instance-profile-tags --instance-profile-name "$P-fixture-profile" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I7 -->
```text
$ aws rds list-tags-for-resource --resource-name arn:aws:rds:us-east-1:<AWS_ACCOUNT_ID>:db:tier2-rds-postgres-baseline-db --query 'sort_by(TagList,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-db"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws rds list-tags-for-resource --resource-name arn:aws:rds:us-east-1:<AWS_ACCOUNT_ID>:subgrp:tier2-rds-postgres-baseline-subnet-group --query 'sort_by(TagList,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-subnet-group"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws rds list-tags-for-resource --resource-name arn:aws:rds:us-east-1:<AWS_ACCOUNT_ID>:pg:tier2-rds-postgres-baseline-pg --query 'sort_by(TagList,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-pg"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=vpc-0603ee06964e59be2 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-vpc"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=subnet-056d61ab0ce6faeaf --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-private-a"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=subnet-041f0ee43a49b891b --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-private-b"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-09d00f66051d7eec8 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-rds-sg"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-096585e4a9af93130 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-client-sg"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-08b05793f7571fc19 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-fixture-sg"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Role",
        "test-fixture"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-0a1d8fddad24d6ee5 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-endpoint-sg"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Role",
        "test-fixture"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=vpce-078ceb12e4c50f1fa --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-secretsmanager-endpoint"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Role",
        "test-fixture"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=i-02f79aa8c474c12ab --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-fixture"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Role",
        "test-fixture"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=vol-0bfeaefea34933c13 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-role-tags --role-name tier2-rds-postgres-baseline-fixture-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-fixture-role"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Role",
        "test-fixture"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-instance-profile-tags --instance-profile-name tier2-rds-postgres-baseline-fixture-profile --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-rds-postgres-baseline-fixture-profile"
    ],
    [
        "Project",
        "tier2-rds-postgres-baseline"
    ],
    [
        "Role",
        "test-fixture"
    ],
    [
        "Tier",
        "tier2"
    ]
]
read in this order: the database, the subnet group, the parameter group, the VPC, the two subnets, the groups of the database, its clients, the fixture and the endpoint, the endpoint, the instance, its root volume, the role and the instance profile. The root volume has no Name tag, and the policy inside the role takes no tags
the secret is not in this list: RDS makes it, it is no resource of the code, and it does not carry the tags of the project
result of I7: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I7.*
<!-- /evidence -->

The test fixture: the instance, its disk, the endpoint and the role. Keep the ID of the instance and of the volume for steps 8 and 10:

```bash
INSTANCE=$(aws ec2 describe-instances --filters Name=tag:Name,Values="$P-fixture" Name=instance-state-name,Values=running --query 'Reservations[].Instances[].InstanceId' --output text)
aws ec2 describe-instances --instance-ids "$INSTANCE" --query 'Reservations[].Instances[].{Instance:InstanceId,State:State.Name,Type:InstanceType,Image:ImageId,HasPublicAddress:PublicIpAddress!=`null`,KeyPair:KeyName,MetadataToken:MetadataOptions.HttpTokens,Groups:sort(SecurityGroups[].GroupName)}' --output json
aws ec2 describe-volumes --filters Name=attachment.instance-id,Values="$INSTANCE" --query 'Volumes[].{Volume:VolumeId,Instance:Attachments[0].InstanceId,Type:VolumeType,Encrypted:Encrypted,SizeGiB:Size,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values="$VPC" --query 'VpcEndpoints[].{Endpoint:VpcEndpointId,Service:ServiceName,Kind:VpcEndpointType,State:State,PrivateName:PrivateDnsEnabled}' --output json
aws iam get-role --role-name "$P-fixture-role" --query 'Role.{Role:RoleName,Trust:AssumeRolePolicyDocument.Statement}' --output json
aws iam list-attached-role-policies --role-name "$P-fixture-role" --query 'AttachedPolicies[].PolicyName' --output json
aws iam list-role-policies --role-name "$P-fixture-role" --query PolicyNames --output json
aws iam get-role-policy --role-name "$P-fixture-role" --policy-name "$P-fixture-secret-read" --query PolicyDocument.Statement --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I8 -->
```text
$ aws ec2 describe-instances --instance-ids i-02f79aa8c474c12ab --query 'Reservations[].Instances[].{Instance:InstanceId,State:State.Name,Type:InstanceType,Image:ImageId,Zone:Placement.AvailabilityZone,Subnet:SubnetId,HasPublicAddress:PublicIpAddress!=`null`,KeyPair:KeyName,MetadataToken:MetadataOptions.HttpTokens,Groups:sort(SecurityGroups[].GroupName)}' --output json
[
    {
        "Instance": "i-02f79aa8c474c12ab",
        "State": "running",
        "Type": "t3.micro",
        "Image": "ami-03bb220679d2049ac",
        "Zone": "us-east-1a",
        "Subnet": "subnet-056d61ab0ce6faeaf",
        "HasPublicAddress": false,
        "KeyPair": null,
        "MetadataToken": "required",
        "Groups": [
            "tier2-rds-postgres-baseline-client-sg",
            "tier2-rds-postgres-baseline-fixture-sg"
        ]
    }
]
$ aws ec2 describe-volumes --filters Name=attachment.instance-id,Values=i-02f79aa8c474c12ab --query 'Volumes[].{Volume:VolumeId,Instance:Attachments[0].InstanceId,Type:VolumeType,Encrypted:Encrypted,SizeGiB:Size,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
[
    {
        "Volume": "vol-0bfeaefea34933c13",
        "Instance": "i-02f79aa8c474c12ab",
        "Type": "gp3",
        "Encrypted": true,
        "SizeGiB": 8,
        "DeletedWithInstance": true
    }
]
$ aws ec2 describe-vpc-endpoints --vpc-endpoint-ids vpce-078ceb12e4c50f1fa --query 'VpcEndpoints[].{Endpoint:VpcEndpointId,Service:ServiceName,Kind:VpcEndpointType,State:State,Vpc:VpcId,Subnets:SubnetIds,Groups:Groups[].GroupId,PrivateName:PrivateDnsEnabled}' --output json
[
    {
        "Endpoint": "vpce-078ceb12e4c50f1fa",
        "Service": "com.amazonaws.us-east-1.secretsmanager",
        "Kind": "Interface",
        "State": "available",
        "Vpc": "vpc-0603ee06964e59be2",
        "Subnets": [
            "subnet-056d61ab0ce6faeaf"
        ],
        "Groups": [
            "sg-0a1d8fddad24d6ee5"
        ],
        "PrivateName": true
    }
]
the policy of the endpoint allows secretsmanager:GetSecretValue on the secret of this database and nothing else: yes
$ aws iam get-role --role-name tier2-rds-postgres-baseline-fixture-role --query 'Role.{Role:RoleName,Trust:AssumeRolePolicyDocument.Statement}' --output json
{
    "Role": "tier2-rds-postgres-baseline-fixture-role",
    "Trust": [
        {
            "Effect": "Allow",
            "Principal": {
                "Service": "ec2.amazonaws.com"
            },
            "Action": "sts:AssumeRole"
        }
    ]
}
$ aws iam list-attached-role-policies --role-name tier2-rds-postgres-baseline-fixture-role --query 'AttachedPolicies[].PolicyName' --output json
[]
$ aws iam list-role-policies --role-name tier2-rds-postgres-baseline-fixture-role --query PolicyNames --output json
[
    "tier2-rds-postgres-baseline-fixture-secret-read"
]
$ aws iam get-role-policy --role-name tier2-rds-postgres-baseline-fixture-role --policy-name tier2-rds-postgres-baseline-fixture-secret-read --query PolicyDocument.Statement --output json
[
    {
        "Action": "secretsmanager:GetSecretValue",
        "Effect": "Allow",
        "Resource": "arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:rds!db-799e2e6c-9939-453c-a772-b2a8dcc59049-vdqVBA"
    }
]
the resource in the policy of the role is the ARN of the secret of this database: yes
result of I8: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I8.*
<!-- /evidence -->

A second plan reads every resource again and must find nothing to change:

```bash
terraform plan -var enable_test_fixture=true
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 2 block I9 -->
```text
$ terraform plan -input=false -no-color -var enable_test_fixture=true -out=rds-postgres-baseline-deployment-01-refresh.tfplan
  ended with exit code 0; No changes. Your infrastructure matches the configuration.
  resources it would change: none
  it is saved only to be read, and it is never applied
result of I9: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 2, block I9.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each label and value was read there. They are a reader's guide; the evidence is the CLI checks.

> **These pages show your account ID.** It stands in the account menu at the top right on every page, and also:
> - on the page of the database: in **Masters credentials ARN** and in the code under **Connection steps**, both on the first tab; in **Amazon Resource Name (ARN)** and **Master credentials ARN** on the tab **Configuration**; and in the address behind **Manage tags**
> - on the page of the subnet group: in **ARN** and behind **Manage tags**
> - on the pages of the VPC, the subnets, the route table and the security groups: in **Owner** or **Owner ID**, and in each ARN
> - on the page of the instance: in **Instance ARN**, behind **Learn more** beside AWS Compute Optimizer, in **Owner** on the tab **Details** and in **Owner ID** on the tab **Security**
>
> Copied text can carry it in hidden links. The page of the database shows the endpoint, and that of the instance its private address. Do not share an image or a copy of these pages.

> **On the page of the database, do not run the command under "Connection steps".** It reads the password from AWS Secrets Manager and puts it on a command line. Do not press **Generate Secret**, and leave the links **View in Secrets Manager** (first tab) and **Manage in Secrets Manager** (tab **Configuration**) alone: the page of a secret has a button that shows the password.

1. **The database, its network.** Go to **Aurora and RDS**, **Databases**, and choose `tier2-rds-postgres-baseline-db`. The **Summary** shows **Status** `Available` and **Class** `db.t3.micro`. In the tab **Connectivity & security** choose **Endpoints** under **Connect using**, which makes the page shorter, and scroll down. Look for **Port** `5432`, **Availability Zone** `us-east-1b` (yours can be the other one), **VPC** `tier2-rds-postgres-baseline-vpc`, **Subnet group** `tier2-rds-postgres-baseline-subnet-group`, **VPC security groups** `tier2-rds-postgres-baseline-rds-sg`, `Active`, **Publicly accessible** `No`, and **Certificate authority** `rds-ca-rsa2048-g1`.
2. **Its settings.** Go to the tab **Configuration**. Look for **Engine version** `16.16`, **DB name** `appdb`, **Master username** `dbadmin`, **DB instance parameter group** `tier2-rds-postgres-baseline-pg`, `In sync`, **Deletion protection** `Disabled`, **Instance class** `db.t3.micro`, **Multi-AZ** `No`, **Encryption** `Enabled`, **AWS KMS key** `aws/rds`, **Storage type** `General Purpose SSD (gp3)` and **Storage** `20 GiB`.
3. **Its upgrades and backups.** Go to the tab **Maintenance & backups**. Look for **Auto minor version upgrade** `Enabled`, and further down for **Automated backups** `Enabled (1 Day)`. Do not press **Take snapshot**: a snapshot made by hand stays after the destroy and costs money.
4. **Its tags.** Go to the tab **Tags**. Look for `ManagedBy` = `terraform`, `Name` = `tier2-rds-postgres-baseline-db`, `Project` = `tier2-rds-postgres-baseline` and `Tier` = `tier2`.
5. **The subnet group.** Go to **Aurora and RDS**, **Subnet groups**, and choose `tier2-rds-postgres-baseline-subnet-group`. Look for **Description** `The two private subnets of tier2-rds-postgres-baseline`, for the **VPC ID**, and under **Subnets (2)** for `10.0.1.0/24` in `us-east-1a` and `10.0.2.0/24` in `us-east-1b`.
6. **The parameter group.** Go to **Aurora and RDS**, **Parameter groups**, and choose `tier2-rds-postgres-baseline-pg`. Under **Details** look for **Parameter group family** `postgres16` and **Description** `PostgreSQL 16 of tier2-rds-postgres-baseline, SCRAM passwords only`. In the list **Parameters** type `accepted_password` into **Filter Parameters**: `rds.accepted_password_auth_method` has the **Value** `scram` and the **Source** `Modified`. Then type `force_ssl`: `rds.force_ssl` has the **Value** `1` and the **Source** `System default`.
7. **The VPC.** Go to **VPC**, **Your VPCs**, and choose the ID in the row `tier2-rds-postgres-baseline-vpc`. Under **Details** look for **State** `Available`, **IPv4 CIDR** `10.0.0.0/16`, **DNS resolution** `Enabled`, **DNS hostnames** `Enabled` and **Default VPC** `No`. **Main route table** names the table of point 9.
8. **The two subnets.** Go to **VPC**, **Subnets**, and choose the ID in the row `tier2-rds-postgres-baseline-private-a`, then the one in the row `tier2-rds-postgres-baseline-private-b`. Look for **IPv4 CIDR** `10.0.1.0/24` and `10.0.2.0/24`, for **Availability Zone** with `us-east-1a` and `us-east-1b`, and in both for **Auto-assign public IPv4 address** `No`.
9. **The route table.** Go to **VPC**, **Route tables**, and choose the ID in the row whose **VPC** is `tier2-rds-postgres-baseline-vpc`. The tab **Routes** says `Routes (1)`: **Destination** `10.0.0.0/16`, **Target** `local`, **Status** `Active`.
10. **The security group of the database.** Go to **EC2**, **Security Groups**, and choose the ID in the row `tier2-rds-postgres-baseline-rds-sg`. Look for **Inbound rules count** `1 Permission entry` and **Outbound rules count** `0 Permission entries`. The one row under **Inbound rules** has **Type** `PostgreSQL`, **Port range** `5432`, and as **Source** the group `tier2-rds-postgres-baseline-client-sg`.
11. **The security group of the clients.** Choose the link in that column **Source**. Look for **Inbound rules count** `0 Permission entries`. In the tab **Outbound rules** the one row has **Type** `PostgreSQL`, **Port range** `5432` and **Destination** `10.0.0.0/16`.
12. **The security group of the endpoint, test fixture.** Go back to **Security Groups** and choose the ID in the row `tier2-rds-postgres-baseline-endpoint-sg`. The one row under **Inbound rules** has **Type** `HTTPS`, **Port range** `443`, and as **Source** the group `tier2-rds-postgres-baseline-fixture-sg`. **Outbound rules count** is `0 Permission entries`.
13. **The test instance.** Go to **EC2**, **Instances**, and choose the ID in the row `tier2-rds-postgres-baseline-fixture`. In the **Instance summary** look for **Instance state** `Running`, **Instance type** `t3.micro`, no value under **Public IPv4 address**, **IAM role** `tier2-rds-postgres-baseline-fixture-role`, and **IMDSv2** `Required`.
14. **Its rules.** Go to the tab **Security**. **Security groups** names two, `tier2-rds-postgres-baseline-client-sg` and `tier2-rds-postgres-baseline-fixture-sg`. **Inbound rules** says `No rules to display`. **Outbound rules** has two rows, `5432` and `443`, both `TCP` to `10.0.0.0/16`.
15. **Its disk.** Go to the tab **Storage**, table **Block devices**. Look for one volume of `8` GiB with `Yes` for encryption, and scroll the table to the right for **Delete on termination** `Yes`.

The role, the endpoint and the secret are checked by the commands above and have no console step here.

### Via Terraform Output

The six outputs. None of them is the password:

```bash
terraform output
```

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

## 8. Prove the Behavior

Five checks show that the database can be used, and that it refuses what it should refuse. One program makes all of them. It runs once, at the first start of the test instance, and writes one line to the console (`docs/design-decisions.md`, decision 9). The line can take some minutes to appear. B1 proves the network: the name of the database leads to an address inside the VPC, and port 5432 answers:

```bash
aws ec2 get-console-output --instance-id "$INSTANCE" --latest --query Output --output text | grep DB-FIXTURE
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 3 block B1 -->
```text
$ aws ec2 get-console-output --instance-id i-02f79aa8c474c12ab --latest --query Output --output text
DB-FIXTURE address=inside port=open plain=28000 tls=TLSv1.3 certificate=verified secret=read tries=4 login=ok major=16 user=expected encrypted=yes row=read-back wrong=28P01 broken=none
of the console output only this line is kept
the console output was read 1 time(s) until it held the line
steps of the program that ended with an error: none
address=inside: every address the name of the database resolves to, asked from the instance, against 10.0.0.0/16
port=open: a TCP connection to port 5432
result of B1: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

> The full console output can hold private addresses. Do not share it; the `grep` keeps the one line.

The other four checks read the same line. B2 proves that the server insists on encryption. The program asked for a session without it, and the server answered with an error code. The codes are those of PostgreSQL ([PostgreSQL Error Codes](https://www.postgresql.org/docs/16/errcodes-appendix.html)):

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 3 block B2 -->
```text
the same line; the program asked for a session without encryption
plain=28000: the code of the server's answer. 28000 is the PostgreSQL code invalid_authorization_specification
result of B2: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

B3 proves who is on the other side. The program trusts one certificate only, the file in `certs/`, and it compares the name in the certificate with the name it asked for:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 3 block B3 -->
```text
the same line; the program trusts only the certificate file of the project, certs/rds-ca-rsa2048-g1-us-east-1.crt, and compares the name in the certificate with the name it asked for
tls=TLSv1.3 certificate=verified
result of B3: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

B4 proves the login. The program read the password under the role of the instance, logged in, asked the server who it is, and wrote and read one row:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 3 block B4 -->
```text
the same line; the program read the secret through the endpoint, at try 4, and logged in with SCRAM-SHA-256 over the verified connection. It never prints the password
secret=read login=ok
major=16: the major version, from server_version_num
user=expected: current_user against dbadmin
encrypted=yes: the column ssl of pg_stat_ssl for this session
row=read-back: one row written to a temporary table and read again
result of B4: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 3, block B4.*
<!-- /evidence -->

> `tries=4` means that the first three requests for the secret were not answered with it. A new permission and a new endpoint take a moment to work, and the program asks up to 30 times, 10 seconds apart (`fixture.tf`).

B5 proves the refusal. Only after the login had worked, the program tried again with a fixed text that is not the password. So the refusal cannot come from anything else:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 3 block B5 -->
```text
the same line; asked only after the login of B4 had worked, with a fixed text that is not the password
wrong=28P01: the code of the server's answer. 28P01 is the PostgreSQL code invalid_password
result of B5: PASS
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 3, block B5.*
<!-- /evidence -->

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see the fifteen resources, and the image lookup of the test fixture with `data.` in front. There is no line for the secret, because RDS made it and not Terraform. The fifteen the state held in deployment-01, read directly after the apply, are in the output of step 6; the list read directly before the destroy is in the output of step 10.

---

## 10. Destroy the Infrastructure

Deletes the database with its storage, its backups and its secret, then the network, the groups and the test fixture. **No final snapshot is made, so everything in the database is gone and nobody can restore it** (`docs/design-decisions.md`, decision 7):

```bash
terraform destroy -var enable_test_fixture=true
```

Expected output of the destroy:

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the command of this block after one typed yes given to the script
$ terraform destroy -input=false -no-color -auto-approve -var enable_test_fixture=true
Destroy complete! Resources: 15 destroyed.
resource addresses in the state directly before the destroy, 15, from terraform state list; the data source is left out:
  aws_db_instance.main
  aws_db_parameter_group.main
  aws_db_subnet_group.main
  aws_iam_instance_profile.fixture[0]
  aws_iam_role.fixture[0]
  aws_iam_role_policy.fixture[0]
  aws_instance.fixture[0]
  aws_security_group.client
  aws_security_group.endpoint[0]
  aws_security_group.fixture[0]
  aws_security_group.rds
  aws_subnet.private_a
  aws_subnet.private_b
  aws_vpc.main
  aws_vpc_endpoint.secretsmanager[0]
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and nothing of this project's names or with its tag was found in the account
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. The first command must end with `DBInstanceNotFound`, the role with `NoSuchEntity`, and the instance must read `terminated`; AWS still shows a terminated instance for a short time ([How instance termination works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-termination-works.html)). Each of the others must return an empty list, `[]`. The query for secrets lists every secret RDS made in the Region, so with a second database of that kind it is not empty:

```bash
aws rds describe-db-instances --db-instance-identifier tier2-rds-postgres-baseline-db --query 'DBInstances[].DBInstanceStatus' --output json
aws rds describe-db-snapshots --query "DBSnapshots[?DBInstanceIdentifier=='tier2-rds-postgres-baseline-db'].DBSnapshotIdentifier" --output json
aws rds describe-db-instance-automated-backups --query "DBInstanceAutomatedBackups[?DBInstanceIdentifier=='tier2-rds-postgres-baseline-db'].Status" --output json
aws secretsmanager list-secrets --include-planned-deletion --query "SecretList[?starts_with(Name, 'rds!db')].Name" --output json
aws ec2 describe-vpcs --filters Name=tag:Project,Values=tier2-rds-postgres-baseline --query 'Vpcs[].VpcId' --output json
aws ec2 describe-vpc-endpoints --filters Name=tag:Project,Values=tier2-rds-postgres-baseline --query 'VpcEndpoints[].VpcEndpointId' --output json
aws iam get-role --role-name tier2-rds-postgres-baseline-fixture-role --query Role.RoleName --output text
aws ec2 describe-instances --instance-ids <instance-id> --query 'Reservations[].Instances[].State.Name' --output text
aws ec2 describe-volumes --filters Name=tag:Project,Values=tier2-rds-postgres-baseline --query 'Volumes[].VolumeId' --output json
```

<!-- evidence: rds-postgres-baseline-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy; AWS still lists a terminated instance for a while
the database tier2-rds-postgres-baseline-db: absent
a snapshot of it, final, manual or automated: absent
a kept automated backup of it: absent
the subnet group tier2-rds-postgres-baseline-subnet-group: absent
the parameter group tier2-rds-postgres-baseline-pg: absent
the secret rds!db-799e2e6c-9939-453c-a772-b2a8dcc59049-vdqVBA, those scheduled for deletion among them: absent
any secret whose name begins with rds!db, those scheduled for deletion among them: absent
a log group under /aws/rds: absent
the VPC tier2-rds-postgres-baseline-vpc: absent
a subnet with the project's tag: absent
a security group whose name begins with tier2-rds-postgres-baseline: absent
a VPC endpoint in the Region: absent
the role tier2-rds-postgres-baseline-fixture-role: absent
the instance profile tier2-rds-postgres-baseline-fixture-profile: absent
the instance i-02f79aa8c474c12ab: terminated
its root volume vol-0bfeaefea34933c13: absent
an instance that is not terminated, with the tag Project = tier2-rds-postgres-baseline: absent
a volume with the tag Project = tier2-rds-postgres-baseline: absent
any resource of us-east-1 with the tag Project = tier2-rds-postgres-baseline; the tag service still lists 3, each read as gone by its own call: absent
an instance or a network interface in the default VPC, which stays, vpc-051cf3bacc1eff110: absent
the local state lists no resource: yes
the backup state file the destroy left holds no password, by field name and empty or not: yes
stays, as before the deployment: the default VPC, the role AWSServiceRoleForRDS, the parameter group default.postgres16 and the managed keys of AWS
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent or terminated at the first read and were read again: none
result of the cleanup: PASS, nothing of this deployment is left running
```
*Source: `docs/evidence/rds-postgres-baseline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

**Cost control:** this deployment was planned with rates read from the AWS Price List service for `us-east-1` before the apply: USD 0.018 per hour for the `db.t3.micro` with PostgreSQL in one zone, USD 0.115 per GB-month for its gp3 storage, USD 0.40 per month for the secret, USD 0.01 per hour for the endpoint in one zone, USD 0.0104 per hour for a `t3.micro` with Linux, and USD 0.08 per GB-month for its gp3 disk. With 730 hours to a month that is about USD 0.043 per hour, or about USD 1.03 for a day left running by mistake. Without the test fixture it is about USD 0.022 per hour. Surplus CPU credits cost USD 0.075 per vCPU-hour for the database and USD 0.05 for the instance, only above the baseline. Requests to AWS Secrets Manager cost USD 0.05 per 10,000. Data through the endpoint is not in these figures. Rates change, so read them again before you rely on them.

---

## Optional: Another Region, Name or User, or No Test Fixture

All variables can be overridden with the `-var` flag. Without `enable_test_fixture` you get the eight resources of the project and no instance:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var="project_name=tier2-rds-postgres-baseline-dev" \
  -var="db_username=labadmin" \
  -out=rds-postgres-baseline-dev.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
aws_region   = "us-west-2"
project_name = "tier2-rds-postgres-baseline-dev"
db_username  = "labadmin"
```

There is no variable for a password, and none belongs into that file. The apply takes the plan file and no `-var`; give the same values to `terraform destroy` again. Set `AWS_REGION` to the same Region for the AWS CLI. In another Region the test fixture needs the root certificate of that Region in `certs/`; without it the certificate check of step 8 fails, and the login with it. The cleanup of step 10 and the variable `P` of step 7 use the default name; change it there if you change `project_name`.
