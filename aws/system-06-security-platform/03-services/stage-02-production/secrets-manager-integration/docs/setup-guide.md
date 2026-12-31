# Setup Guide: Secrets Manager Integration

Step-by-step instructions to deploy, verify, and tear down the Secrets Manager Integration using Terraform.

This module provisions one secret in AWS Secrets Manager and an IAM role for Amazon EC2 that may read it. It demonstrates how a password can be generated and stored by code without standing in the state or in a plan, and how the right to read it is given and proven, as part of the Security Platform. The test fixture is on in this guide: one small instance that reads the secret.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/secrets-manager-integration-deployment-01.txt` and followed by its source. The account ID is masked as `<AWS_ACCOUNT_ID>`, also inside each ARN. No command printed the password, and no address of the instance was written. Resource IDs and the six characters at the end of the secret's ARN are shown as they were and will differ in your account, and so can the image, because the code picks the newest one. The deployment's scripts added `-input=false` and `-no-color` to the plan and the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The variables such as `$ROLE`, the `grep` lines, the two `jq` commands of step 7, which stand for a check the deployment's script made itself, and the commands that confirm the cleanup in step 10 are this guide's way to the same reads; nobody ran them in this form in deployment-01.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.11.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| Providers | AWS `~> 5.89`, locked at 5.100.0, and random `~> 3.7`, locked at 3.8.1, by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| A default VPC | One in the Region, for the test fixture only, with a default subnet in its first zone |
| `jq` | For the check of the plan and the state in step 7 |
| Permissions | In AWS Secrets Manager: create, describe, list, tag and delete a secret, read its resource policy, write and read its value. In IAM: create, read, tag and delete a role, a policy and an instance profile, attach and detach the policy, pass this one role to Amazon EC2, and simulate its policies. In Amazon EC2: describe VPCs, subnets, zones, images, instances, volumes, security groups and tags; create, tag and delete a security group and set its rules; launch, tag and terminate an instance and read its console output. In AWS KMS: use of the key for Amazon EBS |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-06-security-platform/03-services/stage-02-production/secrets-manager-integration
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active, then see that the Region has a default VPC for the test instance:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[].VpcId' --output json
```

The last command must return one VPC ID. With none, the plan of step 5 stops; make one with `aws ec2 create-default-vpc` ([Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)), or leave the test fixture out.

> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat. Use a named profile; do not export access keys into the shell.

---

## 3. Initialize Terraform

Downloads both providers at the versions the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: secrets-manager-integration-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
+ provider registry.terraform.io/hashicorp/random v3.8.1
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 1, block VERSIONS.*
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
terraform plan -var enable_test_fixture=true -out=secrets-manager-integration-deployment-01.tfplan
terraform show -no-color secrets-manager-integration-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **8 to add**: the six resources of the project and the two of the test fixture. Without the option the plan says 6 to add. Before you go on, read the plan in full with `terraform show secrets-manager-integration-deployment-01.tfplan`: who may assume the role, the one action of the policy, the recovery window, no inbound rule, and the image ID.

> The plan does not hold the password (`docs/design-decisions.md`, decision 1). It holds the account number and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because it takes the plan file as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). **From here on it costs money.**

```bash
terraform apply secrets-manager-integration-deployment-01.tfplan
```

Expected output of the apply:

<!-- evidence: secrets-manager-integration-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color secrets-manager-integration-deployment-01.tfplan
Apply complete! Resources: 8 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 8, from terraform state list; the data sources are left out:
  aws_iam_instance_profile.secret_consumer
  aws_iam_policy.secret_read
  aws_iam_role.secret_consumer
  aws_iam_role_policy_attachment.secret_read
  aws_instance.fixture[0]
  aws_secretsmanager_secret.db_credentials
  aws_secretsmanager_secret_version.db_credentials
  aws_security_group.fixture[0]
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> If the apply fails or is interrupted, some resources can already exist. Run `terraform destroy -var enable_test_fixture=true` to remove what the state lists. What AWS was making at that moment can exist without being in the state; section 6 of `docs/troubleshooting.md` shows what to do with a secret in that case.

---

## 7. Verify the Secret and the Role in AWS

The password is in AWS Secrets Manager and nowhere else. **No command of this guide prints it.** The AWS provider reads the value itself whenever Terraform refreshes the version of the secret, and stores nothing of it ([secret_version.go of the AWS provider, v5.100.0](https://github.com/hashicorp/terraform-provider-aws/blob/v5.100.0/internal/service/secretsmanager/secret_version.go)). Leave the variable `TF_LOG` unset: it makes Terraform write detailed logs ([Enable Terraform logs](https://developer.hashicorp.com/terraform/internals/debugging)), and such a log could hold the value. `aws secretsmanager get-secret-value` without a `--query` prints it to the screen, where a terminal log, a recording or a colleague can keep it. To check this project you do not need to see it.

### Via AWS CLI

Set the values the commands of this guide need, then read the secret, its settings and its resource policy:

```bash
SECRET=$(terraform output -raw secret_name)
ROLE=$(terraform output -raw consumer_role_name)
PROFILE=tier2-secrets-manager-integration-consumer-profile
aws secretsmanager describe-secret --secret-id "$SECRET" --query '{Name:Name,Key:KmsKeyId,Rotation:RotationEnabled,ScheduledForDeletion:DeletedDate,Replicas:ReplicationStatus}' --output json
aws secretsmanager get-resource-policy --secret-id "$SECRET" --query '{Name:Name,ResourcePolicy:ResourcePolicy}' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I1 -->
```text
$ aws secretsmanager describe-secret --secret-id tier2-secrets-manager-integration-db-credentials --query '{Name:Name,Key:KmsKeyId,Rotation:RotationEnabled,ScheduledForDeletion:DeletedDate,Replicas:ReplicationStatus}' --output json
{
    "Name": "tier2-secrets-manager-integration-db-credentials",
    "Key": null,
    "Rotation": null,
    "ScheduledForDeletion": null,
    "Replicas": null
}
$ aws secretsmanager get-resource-policy --secret-id tier2-secrets-manager-integration-db-credentials --query '{Name:Name,ResourcePolicy:ResourcePolicy}' --output json
{
    "Name": "tier2-secrets-manager-integration-db-credentials",
    "ResourcePolicy": null
}
no Key in the answer means the AWS managed key aws/secretsmanager
result of I1: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The versions of the secret, by their labels. There must be exactly one, the current one (`docs/design-decisions.md`, decision 2):

```bash
aws secretsmanager list-secret-version-ids --secret-id "$SECRET" --include-deprecated --query 'Versions[].VersionStages' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I2 -->
```text
$ aws secretsmanager list-secret-version-ids --secret-id tier2-secrets-manager-integration-db-credentials --include-deprecated --query 'Versions[].VersionStages' --output json
[
    [
        "AWSCURRENT"
    ]
]
result of I2: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The role: who may assume it, what is attached to it, and the instance profile that holds it:

```bash
aws iam get-role --role-name "$ROLE" --query 'Role.{Role:RoleName,Trust:AssumeRolePolicyDocument.Statement}' --output json
aws iam list-attached-role-policies --role-name "$ROLE" --query 'AttachedPolicies[].PolicyName' --output json
aws iam list-role-policies --role-name "$ROLE" --query PolicyNames --output json
aws iam get-instance-profile --instance-profile-name "$PROFILE" --query 'InstanceProfile.{Profile:InstanceProfileName,Roles:Roles[].RoleName}' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I3 -->
```text
$ aws iam get-role --role-name tier2-secrets-manager-integration-consumer-role --query 'Role.{Role:RoleName,Trust:AssumeRolePolicyDocument.Statement}' --output json
{
    "Role": "tier2-secrets-manager-integration-consumer-role",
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
$ aws iam list-attached-role-policies --role-name tier2-secrets-manager-integration-consumer-role --query 'AttachedPolicies[].PolicyName' --output json
[
    "tier2-secrets-manager-integration-secret-read"
]
$ aws iam list-role-policies --role-name tier2-secrets-manager-integration-consumer-role --query PolicyNames --output json
[]
$ aws iam get-instance-profile --instance-profile-name tier2-secrets-manager-integration-consumer-profile --query 'InstanceProfile.{Profile:InstanceProfileName,Roles:Roles[].RoleName}' --output json
{
    "Profile": "tier2-secrets-manager-integration-consumer-profile",
    "Roles": [
        "tier2-secrets-manager-integration-consumer-role"
    ]
}
result of I3: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The policy. It must name one action and one ARN (`docs/design-decisions.md`, decision 6):

```bash
POLICY=$(aws iam list-attached-role-policies --role-name "$ROLE" --query 'AttachedPolicies[0].PolicyArn' --output text)
aws iam get-policy --policy-arn "$POLICY" --query 'Policy.{Policy:PolicyName,DefaultVersion:DefaultVersionId,AttachedTo:AttachmentCount}' --output json
aws iam get-policy-version --policy-arn "$POLICY" --version-id v1 --query PolicyVersion.Document.Statement --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I4 -->
```text
$ aws iam get-policy --policy-arn arn:aws:iam::<AWS_ACCOUNT_ID>:policy/tier2-secrets-manager-integration-secret-read --query 'Policy.{Policy:PolicyName,DefaultVersion:DefaultVersionId,AttachedTo:AttachmentCount}' --output json
{
    "Policy": "tier2-secrets-manager-integration-secret-read",
    "DefaultVersion": "v1",
    "AttachedTo": 1
}
$ aws iam get-policy-version --policy-arn arn:aws:iam::<AWS_ACCOUNT_ID>:policy/tier2-secrets-manager-integration-secret-read --version-id v1 --query PolicyVersion.Document.Statement --output json
[
    {
        "Action": "secretsmanager:GetSecretValue",
        "Effect": "Allow",
        "Resource": "arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:tier2-secrets-manager-integration-db-credentials-XEAtpK"
    }
]
the resource in the policy is the ARN of this secret: yes
result of I4: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The tags, one call for each resource:

```bash
aws secretsmanager describe-secret --secret-id "$SECRET" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws iam list-role-tags --role-name "$ROLE" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws iam list-policy-tags --policy-arn "$POLICY" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws iam list-instance-profile-tags --instance-profile-name "$PROFILE" --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
aws ec2 describe-tags --filters Name=resource-id,Values=<resource-id> --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I5 -->
```text
$ aws secretsmanager describe-secret --secret-id tier2-secrets-manager-integration-db-credentials --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-secrets-manager-integration-db-credentials"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-role-tags --role-name tier2-secrets-manager-integration-consumer-role --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-secrets-manager-integration-consumer-role"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-policy-tags --policy-arn arn:aws:iam::<AWS_ACCOUNT_ID>:policy/tier2-secrets-manager-integration-secret-read --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-secrets-manager-integration-secret-read"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws iam list-instance-profile-tags --instance-profile-name tier2-secrets-manager-integration-consumer-profile --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-secrets-manager-integration-consumer-profile"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-0bf3c601c8cd66be2 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-secrets-manager-integration-fixture-sg"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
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
$ aws ec2 describe-tags --filters Name=resource-id,Values=i-0eb9856c7b764901c --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-secrets-manager-integration-fixture"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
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
$ aws ec2 describe-tags --filters Name=resource-id,Values=vol-0f43ef7b22bb83556 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Project",
        "tier2-secrets-manager-integration"
    ],
    [
        "Tier",
        "tier2"
    ]
]
read in this order: the secret, the role, the policy, the instance profile, the security group, the instance and its root volume, which has no Name tag. The version of the secret and the attachment take no tags
result of I5: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

That the password is in neither the plan nor the state. Both commands print `true` for a field that is empty and `false` for one that is not, and never the content:

```bash
terraform show -json secrets-manager-integration-deployment-01.tfplan | jq -c '[.. | objects | select(.type? == "aws_secretsmanager_secret_version") | (.values // .change.after // empty) | {secret_string, secret_string_wo} | map_values(. == null or . == "")] | unique'
jq -c '[.resources[] | select(.type == "aws_secretsmanager_secret_version") | .instances[].attributes | {secret_string, secret_string_wo} | map_values(. == null or . == "")] | unique' terraform.tfstate
terraform plan -var enable_test_fixture=true
```

Each of the first two must answer with one entry in which both fields are `true`, and the last command must say "No changes". The deployment's script looked at more fields, and at the state after a refresh as well:

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I6 -->
```text
each line names a field and says empty or not empty; no value was printed or compared
$ terraform show -json secrets-manager-integration-deployment-01.tfplan
  the saved plan, resources of the type random_password: 0
  the saved plan, resources of the type aws_secretsmanager_secret_version: 1
  the saved plan, field secret_string: empty
  the saved plan, field secret_string_wo: empty
  the saved plan, field secret_binary: empty
  the saved plan, other text fields whose name holds password, secret_string or secret_binary and that are not empty: none
read of the state file terraform.tfstate
  the state, resources of the type random_password: 0
  the state, resources of the type aws_secretsmanager_secret_version: 1
  the state, field secret_string: empty
  the state, field secret_string_wo: empty
  the state, field secret_binary: empty
  the state, other text fields whose name holds password, secret_string or secret_binary and that are not empty: none
$ terraform plan -input=false -no-color -var enable_test_fixture=true -out=secrets-manager-integration-deployment-01-refresh.tfplan
  ended with exit code 0; No changes. Your infrastructure matches the configuration.
  this second plan reads every resource again. It is saved only to be read, and it is never applied
$ terraform show -json secrets-manager-integration-deployment-01-refresh.tfplan
  the refreshed state, resources of the type random_password: 0
  the refreshed state, resources of the type aws_secretsmanager_secret_version: 1
  the refreshed state, field secret_string: empty
  the refreshed state, field secret_string_wo: empty
  the refreshed state, field secret_binary: empty
  the refreshed state, other text fields whose name holds password, secret_string or secret_binary and that are not empty: none
result of I6: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I6.*
<!-- /evidence -->

The test instance: its rules, its settings, its instance profile and its disk. Keep the IDs of the instance and the volume for step 10:

```bash
aws ec2 describe-security-groups --group-ids <group-id> --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
aws ec2 describe-instances --instance-ids <instance-id> --query 'Reservations[].Instances[].{Instance:InstanceId,State:State.Name,Type:InstanceType,Image:ImageId,Zone:Placement.AvailabilityZone,Subnet:SubnetId,HasPublicAddress:PublicIpAddress!=`null`,KeyPair:KeyName,MetadataToken:MetadataOptions.HttpTokens}' --output json
aws ec2 describe-iam-instance-profile-associations --filters Name=instance-id,Values=<instance-id> --query 'IamInstanceProfileAssociations[].{Profile:IamInstanceProfile.Arn,State:State}' --output json
aws ec2 describe-volumes --filters Name=attachment.instance-id,Values=<instance-id> --query 'Volumes[].{Volume:VolumeId,Instance:Attachments[0].InstanceId,Type:VolumeType,Encrypted:Encrypted,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 2 block I7 -->
```text
$ aws ec2 describe-security-groups --group-ids sg-0bf3c601c8cd66be2 --query 'SecurityGroups[].{Group:GroupId,Name:GroupName,Vpc:VpcId,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
[
    {
        "Group": "sg-0bf3c601c8cd66be2",
        "Name": "tier2-secrets-manager-integration-fixture-sg",
        "Vpc": "vpc-051cf3bacc1eff110",
        "Inbound": [],
        "Outbound": [
            {
                "Protocol": "tcp",
                "From": 443,
                "To": 443,
                "Ranges": [
                    "0.0.0.0/0"
                ],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": []
            }
        ]
    }
]
$ aws ec2 describe-instances --instance-ids i-0eb9856c7b764901c --query 'Reservations[].Instances[].{Instance:InstanceId,State:State.Name,Type:InstanceType,Image:ImageId,Zone:Placement.AvailabilityZone,Subnet:SubnetId,HasPublicAddress:PublicIpAddress!=`null`,KeyPair:KeyName,MetadataToken:MetadataOptions.HttpTokens}' --output json
[
    {
        "Instance": "i-0eb9856c7b764901c",
        "State": "running",
        "Type": "t3.micro",
        "Image": "ami-03bb220679d2049ac",
        "Zone": "us-east-1a",
        "Subnet": "subnet-018a598ba9c44d495",
        "HasPublicAddress": true,
        "KeyPair": null,
        "MetadataToken": "required"
    }
]
$ aws ec2 describe-iam-instance-profile-associations --filters Name=instance-id,Values=i-0eb9856c7b764901c --query 'IamInstanceProfileAssociations[].{Profile:IamInstanceProfile.Arn,State:State}' --output json
[
    {
        "Profile": "arn:aws:iam::<AWS_ACCOUNT_ID>:instance-profile/tier2-secrets-manager-integration-consumer-profile",
        "State": "associated"
    }
]
$ aws ec2 describe-volumes --filters Name=attachment.instance-id,Values=i-0eb9856c7b764901c --query 'Volumes[].{Volume:VolumeId,Instance:Attachments[0].InstanceId,Type:VolumeType,Encrypted:Encrypted,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
[
    {
        "Volume": "vol-0f43ef7b22bb83556",
        "Instance": "i-0eb9856c7b764901c",
        "Type": "gp3",
        "Encrypted": true,
        "DeletedWithInstance": true
    }
]
result of I7: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 2, block I7.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each label and value was read there. They are a reader's guide; the evidence is the CLI checks.

> **Do not press "Retrieve secret value"** on the page of the secret: it shows the password. These pages also show your account ID: in **Secret ARN**, in the **Summary** of the role under **ARN** and **Instance profile ARN**, in the `Resource` line of the policy's JSON, and for the instance under **Instance ARN**, **Owner** in the tab **Details** and **Owner ID** in the tab **Security**. Copied text can carry it in hidden links. The page of the instance shows its public and private address. Do not share an image or a copy of them.

1. **The secret.** Go to **Secrets Manager**, **Secrets**, and choose `tier2-secrets-manager-integration-db-credentials`. Under **Secret details** look for **Encryption key** `aws/secretsmanager` and for the **Secret name**.
2. **Its resource policy.** In the tab **Overview** look at **Resource permissions**: nothing is listed, and below it stands `No system-managed resource policies.`
3. **Its rotation.** Go to the tab **Rotation**. Look for **Rotation status** `Disabled`.
4. **Its versions.** Go to the tab **Versions**. Look for **Secret versions** `(1)` with `AWSCURRENT` under **Staging labels**.
5. **Its replicas.** Go to the tab **Replication**. Look for **Replication status** `Disabled` and an empty list.
6. **Its tags.** Go to the tab **Tags**. Look for `ManagedBy` = `terraform`, `Name` = `tier2-secrets-manager-integration-db-credentials`, `Project` = `tier2-secrets-manager-integration` and `Tier` = `tier2`.
7. **The role.** Go to **IAM**, **Roles**, which stands directly under **Dashboard**, and choose `tier2-secrets-manager-integration-consumer-role`. In the tab **Permissions** look for **Permissions policies** `(1)` with `tier2-secrets-manager-integration-secret-read`, **Type** `Customer managed`.
8. **Its trust.** Go to the tab **Trust relationships**. Look for one statement: `Allow`, `ec2.amazonaws.com`, `sts:AssumeRole`. The tab **Tags** shows the same four keys, with the name of the role.
9. **The policy.** Go back to the tab **Permissions** and choose the name of the policy. The view **Summary** shows one service, **Secrets Manager**, with **Access level** `Limited: Read`. Choose **JSON** and look for the one action `secretsmanager:GetSecretValue` and the one ARN under `Resource`, without a `*`.
10. **Where it is used.** Go to the tab **Entities attached**. Look for one entity, the role. The tab **Policy versions** shows `Version 1`, `Default`. The tab **Tags** shows the same four keys, with the name of the policy.
11. **The test instance.** Go to **EC2**, **Instances**, and choose the ID in the row `tier2-secrets-manager-integration-fixture`. In the **Instance summary** look for **Instance state** `Running`, **Instance type** `t3.micro`, **IAM role** with the name of the role, and **IMDSv2** `Required`. In the tab **Details**, **Key pair assigned at launch** shows no value.
12. **Its rules.** Go to the tab **Security**. **Inbound rules** says `No rules to display`. **Outbound rules** has one row: `443`, `TCP`, `0.0.0.0/0`.
13. **Its disk.** Go to the tab **Storage**, table **Block devices**. Look for one volume with `Yes` for encryption, and scroll the table to the right for **Delete on termination** `Yes`. The tab **Tags** shows five tags, `Role` = `test-fixture` among them.

### Via Terraform Output

The four outputs. None of them is the password:

```bash
terraform output
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
consumer_role_arn = "arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-secrets-manager-integration-consumer-role"
consumer_role_name = "tier2-secrets-manager-integration-consumer-role"
secret_arn = "arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:tier2-secrets-manager-integration-db-credentials-XEAtpK"
secret_name = "tier2-secrets-manager-integration-db-credentials"
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## 8. Prove the Behavior

Three checks show that the role can read this secret and nothing more. B1 proves the read itself: the startup script of the test instance asks for the secret with the role and writes one line to the console. It keeps the label of the version and drops the rest of the answer (`docs/design-decisions.md`, decision 8). The line can take some minutes to appear:

```bash
aws ec2 get-console-output --instance-id <instance-id> --latest --query Output --output text | grep SECRET-FIXTURE
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 3 block B1 -->
```text
$ aws ec2 get-console-output --instance-id i-0eb9856c7b764901c --latest --query Output --output text
SECRET-FIXTURE read=ok label=AWSCURRENT another_secret=AccessDeniedException attempts=1
of the console output only this line is kept
the console output was read 1 time(s) until it held the line
the instance asked for the secret 1 time(s) until it was allowed or the limit of 30 was reached
it asked with --query 'VersionStages[0]', so the value was neither printed nor written to a file
result of B1: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

> The full console output can hold private addresses. Do not share it; the `grep` keeps the one line.

B2 proves the limit. After its first request had succeeded, the same instance asked for a secret that the policy does not name. The answer is in the same line, under `another_secret`:

<!-- evidence: secrets-manager-integration-deployment-01.txt section 3 block B2 -->
```text
the same line; the instance asked for the secret tier2-secrets-manager-integration-another-secret, which its policy does not name, after its first request had succeeded
answer: AccessDeniedException
result of B2: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

> The account has no secret of that name, and that does not weaken the check. What counts is the code: `AccessDeniedException` is about the permission. A request that is allowed and finds nothing would end with `ResourceNotFoundException` ([GetSecretValue](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_GetSecretValue.html)).

B3 asks the policy simulator of IAM. It evaluates the policies of the role and makes no request to the service ([IAM policy testing with the IAM policy simulator](https://docs.aws.amazon.com/IAM/latest/UserGuide/access_policies_testing-policies.html)). The second command uses the ARN of another name; the third asks for changing and deleting:

```bash
ROLE_ARN=$(terraform output -raw consumer_role_arn)
SECRET_ARN=$(terraform output -raw secret_arn)
aws iam simulate-principal-policy --policy-source-arn "$ROLE_ARN" --action-names secretsmanager:GetSecretValue --resource-arns "$SECRET_ARN" --query 'sort_by(EvaluationResults,&EvalActionName)[].[EvalActionName,EvalDecision]' --output json
aws iam simulate-principal-policy --policy-source-arn "$ROLE_ARN" --action-names secretsmanager:GetSecretValue --resource-arns "${SECRET_ARN/db-credentials-??????/another-secret-AbCdEf}" --query 'sort_by(EvaluationResults,&EvalActionName)[].[EvalActionName,EvalDecision]' --output json
aws iam simulate-principal-policy --policy-source-arn "$ROLE_ARN" --action-names secretsmanager:DeleteSecret secretsmanager:PutSecretValue secretsmanager:UpdateSecret --resource-arns "$SECRET_ARN" --query 'sort_by(EvaluationResults,&EvalActionName)[].[EvalActionName,EvalDecision]' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 3 block B3 -->
```text
$ aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-secrets-manager-integration-consumer-role --action-names secretsmanager:GetSecretValue --resource-arns arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:tier2-secrets-manager-integration-db-credentials-XEAtpK --query 'sort_by(EvaluationResults,&EvalActionName)[].[EvalActionName,EvalDecision]' --output json
[
    [
        "secretsmanager:GetSecretValue",
        "allowed"
    ]
]
$ aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-secrets-manager-integration-consumer-role --action-names secretsmanager:GetSecretValue --resource-arns arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:tier2-secrets-manager-integration-another-secret-AbCdEf --query 'sort_by(EvaluationResults,&EvalActionName)[].[EvalActionName,EvalDecision]' --output json
[
    [
        "secretsmanager:GetSecretValue",
        "implicitDeny"
    ]
]
$ aws iam simulate-principal-policy --policy-source-arn arn:aws:iam::<AWS_ACCOUNT_ID>:role/tier2-secrets-manager-integration-consumer-role --action-names secretsmanager:DeleteSecret secretsmanager:PutSecretValue secretsmanager:UpdateSecret --resource-arns arn:aws:secretsmanager:us-east-1:<AWS_ACCOUNT_ID>:secret:tier2-secrets-manager-integration-db-credentials-XEAtpK --query 'sort_by(EvaluationResults,&EvalActionName)[].[EvalActionName,EvalDecision]' --output json
[
    [
        "secretsmanager:DeleteSecret",
        "implicitDeny"
    ],
    [
        "secretsmanager:PutSecretValue",
        "implicitDeny"
    ],
    [
        "secretsmanager:UpdateSecret",
        "implicitDeny"
    ]
]
the policy simulator makes no request to AWS Secrets Manager. The three requests are for this secret, for an ARN of another name in the same account, and for changing or deleting this secret
result of B3: PASS
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

> `implicitDeny` means that no policy allows the action and none forbids it ([The difference between explicit and implicit denies](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_evaluation-logic_AccessPolicyLanguage_Interplay.html)). An `explicitDeny` here would point to a policy this project does not know.

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see the eight resources, and the lookups of the test fixture with `data.` in front. There is no line for the password. The eight the state held in deployment-01, read directly after the apply, are in the output of step 6; the list read directly before the destroy is in the output of step 10.

---

## 10. Destroy the Infrastructure

Deletes the secret with its password, the role with its policy and instance profile, and the test instance with its volume and security group. **The recovery window is 0, so the password is gone at once and nobody can restore it** (`docs/design-decisions.md`, decision 4):

```bash
terraform destroy -var enable_test_fixture=true
```

Expected output of the destroy:

<!-- evidence: secrets-manager-integration-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the command of this block after one typed yes given to the script
$ terraform destroy -input=false -no-color -auto-approve -var enable_test_fixture=true
Destroy complete! Resources: 8 destroyed.
resource addresses in the state directly before the destroy, 8, from terraform state list; the data sources are left out:
  aws_iam_instance_profile.secret_consumer
  aws_iam_policy.secret_read
  aws_iam_role.secret_consumer
  aws_iam_role_policy_attachment.secret_read
  aws_instance.fixture[0]
  aws_secretsmanager_secret.db_credentials
  aws_secretsmanager_secret_version.db_credentials
  aws_security_group.fixture[0]
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and nothing of this project's names or with its tag was found in the account
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. The first command must end with `ResourceNotFoundException`, the role and the instance profile with `NoSuchEntity`, and the instance must read `terminated`; AWS still shows a terminated instance for a short time ([How instance termination works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-termination-works.html)). Each of the others must return an empty list, `[]`:

```bash
aws secretsmanager describe-secret --secret-id tier2-secrets-manager-integration-db-credentials --query Name --output text
aws secretsmanager list-secrets --include-planned-deletion --filters Key=name,Values=tier2-secrets-manager-integration --query 'SecretList[].Name' --output json
aws iam get-role --role-name tier2-secrets-manager-integration-consumer-role --query Role.RoleName --output text
aws iam get-instance-profile --instance-profile-name tier2-secrets-manager-integration-consumer-profile --query InstanceProfile.InstanceProfileName --output text
aws iam list-policies --scope Local --query "Policies[?PolicyName=='tier2-secrets-manager-integration-secret-read'].PolicyName" --output json
aws ec2 describe-instances --instance-ids <instance-id> --query 'Reservations[].Instances[].State.Name' --output text
aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-secrets-manager-integration-fixture-sg --query 'SecurityGroups[].GroupId' --output json
aws ec2 describe-volumes --filters Name=tag:Project,Values=tier2-secrets-manager-integration --query 'Volumes[].VolumeId' --output json
```

<!-- evidence: secrets-manager-integration-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy; AWS still lists a terminated instance for a while
the secret tier2-secrets-manager-integration-db-credentials, asked by its name: absent
a secret whose name begins with tier2-secrets-manager-integration, those scheduled for deletion among them: absent
the role tier2-secrets-manager-integration-consumer-role: absent
a policy named tier2-secrets-manager-integration-secret-read: absent
the instance profile tier2-secrets-manager-integration-consumer-profile: absent
a security group named tier2-secrets-manager-integration-fixture-sg: absent
the instance i-0eb9856c7b764901c: terminated
its root volume vol-0f43ef7b22bb83556: absent
an instance that is not terminated, with the tag Project = tier2-secrets-manager-integration: absent
a volume with the tag Project = tier2-secrets-manager-integration: absent
an Elastic IP address in us-east-1: absent
any resource of us-east-1 with the tag Project = tier2-secrets-manager-integration; the tag service still lists 2, each read as gone by its own call: absent
an instance or a network interface in the default VPC, which stays, vpc-051cf3bacc1eff110: absent
the local state lists no resource: yes
the backup state file the destroy left holds no password, by field name and empty or not: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent or terminated at the first read and were read again: none
result of the cleanup: PASS, nothing of this deployment is left running
```
*Source: `docs/evidence/secrets-manager-integration-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

**Cost control:** this deployment was planned with rates read from the AWS Price List service for `us-east-1` before the apply: USD 0.40 per month for the secret, USD 0.05 per 10,000 requests to AWS Secrets Manager, USD 0.005 per hour for the public IPv4 address, USD 0.0104 per hour for a `t3.micro` with Linux, and USD 0.08 per GB-month of gp3 storage. With 730 hours to a month and without the disk, whose size the image decides, that is about USD 0.016 per hour, or about USD 0.38 for a day left running by mistake. Without the test fixture only the secret costs money. Surplus CPU credits cost USD 0.05 per vCPU-hour, only above the baseline. Data sent to the internet is not in these figures. Rates change, so read them again before you rely on them.

---

## Optional: Another Region, Name or Recovery Window, or No Test Fixture

All variables can be overridden with the `-var` flag. Without `enable_test_fixture` you get the six resources of the project and no instance:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var="project_name=tier2-secrets-manager-integration-dev" \
  -var="secret_recovery_window_days=7" \
  -out=secrets-manager-integration-dev.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
aws_region                  = "us-west-2"
project_name                = "tier2-secrets-manager-integration-dev"
secret_recovery_window_days = 7
enable_test_fixture         = true
```

Never write a password into that file; this project does not need one. The apply takes the plan file and no `-var`; give the same values to `terraform destroy` again. Set `AWS_REGION` to the same Region for the AWS CLI. With a recovery window of 7 to 30 days the name stays taken for that time after a destroy (`docs/troubleshooting.md`, section 2). The cleanup of step 10 and the variable `PROFILE` of step 7 use the default names; change them there if you change `project_name`.
