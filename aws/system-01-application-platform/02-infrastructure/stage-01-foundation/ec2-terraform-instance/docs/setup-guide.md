# Setup Guide: EC2 Terraform Instance

Step-by-step instructions to deploy, verify, and tear down the EC2 Terraform Instance using Terraform.

This module provisions one Amazon EC2 instance and its security group in the default VPC. It demonstrates a compute baseline that nobody can connect to and that reports by itself that it works, as Infrastructure as Code as part of the Application Platform foundation.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/ec2-terraform-instance-deployment-01.txt` and followed by its source. The public IPv4 address is masked as `<PUBLIC_IP_A>`. The account ID would be masked as `<AWS_ACCOUNT_ID>`; no line of this deployment's output held one. Resource IDs are shown as they were and will differ in your account, and so can the zone and the image, because EC2 picks the zone and the code picks the newest image. The deployment's scripts added `-input=false` and `-no-color` to the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The connection attempts of step 8 were made by the deployment's script itself, so that block holds lines that begin with the word request. The variables such as `$ID`, the check for a default VPC in step 2, the `grep` lines of steps 5 and 8, the `wait` and `timeout` lines of step 8 and the commands that confirm the cleanup in step 10 are this guide's way to the same reads; nobody ran them in this form in deployment-01.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| A default VPC | One in the Region. Not every account has one; step 2 shows how to see it and how to make one |
| Permissions | In Amazon EC2: describe VPCs, subnets, images, instances, volumes, network interfaces, security groups, tags and addresses; create, tag and delete a security group and set its rules; launch, tag and terminate an instance; read its status, its console output and its credit option. In AWS KMS: use of the key for Amazon EBS. For a missing default VPC also creating one |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-01-application-platform/02-infrastructure/stage-01-foundation/ec2-terraform-instance
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active, then see whether the Region has a default VPC:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[].VpcId' --output json
```

The last command must return one VPC ID. With an empty list the plan of step 5 stops; then make a default VPC, once for the Region ([Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)):

```bash
aws ec2 create-default-vpc --query Vpc.VpcId --output text
```

> The default VPC is not part of this project's state. The destroy of step 10 leaves it in place, and other projects in the Region may use it.
>
> Check the account before every apply and every destroy. Do not paste the account ID into an issue, a commit or a chat. Use a named profile; do not export access keys into the shell.

---

## 3. Initialize Terraform

Downloads the AWS provider at the version the lock file records, without changing the lock file:

```bash
terraform init -lockfile=readonly
terraform version
```

Expected output of `terraform version`:

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 1, block VERSIONS.*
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

Saves the plan to a file, so that what you review is exactly what is applied. The plan reads the default VPC and picks the image:

```bash
terraform plan -out=ec2-terraform-instance-deployment-01.tfplan
terraform show -no-color ec2-terraform-instance-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **2 to add**: the security group and the instance. Before you go on, read the plan in full with `terraform show ec2-terraform-instance-deployment-01.tfplan`: no inbound rule, the instance type, `http_tokens` required, `encrypted` true, and the image ID. See which image that is:

```bash
aws ec2 describe-images --image-ids <image-id> --query 'Images[0].[Name,CreationDate,DeprecationTime]' --output text
```

> A saved plan can hold sensitive values and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because it takes the plan file as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). **From here on the instance costs money:**

```bash
terraform apply ec2-terraform-instance-deployment-01.tfplan
```

Expected output of the apply:

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color ec2-terraform-instance-deployment-01.tfplan
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 2, from terraform state list; the two data sources are left out:
  aws_instance.ec2_instance
  aws_security_group.ec2_security_group
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> If the apply fails after the security group was created, the group is in the state and the instance is not. Run `terraform destroy` to remove what the state lists, then start again at step 5.

---

## 7. Verify the Instance in AWS

### Via AWS CLI

Set the instance ID once for the commands of this guide, then read the instance, its VPC and its subnet:

```bash
ID=$(terraform output -raw instance_id)
aws ec2 describe-instances --instance-ids "$ID" --query 'Reservations[0].Instances[0].{State:State.Name,Type:InstanceType,Image:ImageId,Vpc:VpcId,Subnet:SubnetId,Zone:Placement.AvailabilityZone,Groups:SecurityGroups[].GroupId}' --output json
aws ec2 describe-vpcs --vpc-ids <vpc-id> --query 'Vpcs[0].IsDefault' --output json
aws ec2 describe-subnets --subnet-ids <subnet-id> --query 'Subnets[0].{DefaultForItsZone:DefaultForAz,AssignsPublicAddress:MapPublicIpOnLaunch,Zone:AvailabilityZone}' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 2 block I1 -->
```text
$ aws ec2 describe-instances --instance-ids i-0d071b8ecbd161e2f --query 'Reservations[0].Instances[0].{State:State.Name,Type:InstanceType,Image:ImageId,Vpc:VpcId,Subnet:SubnetId,Zone:Placement.AvailabilityZone,Groups:SecurityGroups[].GroupId}' --output json
{
    "State": "running",
    "Type": "t3.micro",
    "Image": "ami-03bb220679d2049ac",
    "Vpc": "vpc-051cf3bacc1eff110",
    "Subnet": "subnet-0de878207c70e2512",
    "Zone": "us-east-1c",
    "Groups": [
        "sg-03bff8672e3d9df76"
    ]
}
$ aws ec2 describe-vpcs --vpc-ids vpc-051cf3bacc1eff110 --query 'Vpcs[0].IsDefault' --output json
true
$ aws ec2 describe-subnets --subnet-ids subnet-0de878207c70e2512 --query 'Subnets[0].{DefaultForItsZone:DefaultForAz,AssignsPublicAddress:MapPublicIpOnLaunch,Zone:AvailabilityZone}' --output json
{
    "DefaultForItsZone": true,
    "AssignsPublicAddress": true,
    "Zone": "us-east-1c"
}
result of I1: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The image the instance was launched from:

```bash
aws ec2 describe-images --image-ids <image-id> --query 'Images[0].{Image:ImageId,Name:Name,Owner:ImageOwnerAlias,Architecture:Architecture}' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 2 block I2 -->
```text
$ aws ec2 describe-images --image-ids ami-03bb220679d2049ac --query 'Images[0].{Image:ImageId,Name:Name,Owner:ImageOwnerAlias,Architecture:Architecture}' --output json
{
    "Image": "ami-03bb220679d2049ac",
    "Name": "al2023-ami-2023.12.20261219.0-kernel-6.18-x86_64",
    "Owner": "amazon",
    "Architecture": "x86_64"
}
result of I2: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The rules of the security group. `Inbound` must be empty (`docs/design-decisions.md`, decision 2):

```bash
aws ec2 describe-security-groups --group-ids <group-id> --query 'SecurityGroups[0].{Name:GroupName,Description:Description,Inbound:IpPermissions,Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,To:IpRanges[].CidrIp,ToIpv6:Ipv6Ranges[].CidrIpv6}}' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 2 block I3 -->
```text
$ aws ec2 describe-security-groups --group-ids sg-03bff8672e3d9df76 --query 'SecurityGroups[0].{Name:GroupName,Description:Description,Inbound:IpPermissions,Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,To:IpRanges[].CidrIp,ToIpv6:Ipv6Ranges[].CidrIpv6}}' --output json
{
    "Name": "tier2-ec2-terraform-instance-sg",
    "Description": "No inbound rule. All outbound traffic is allowed",
    "Inbound": [],
    "Outbound": [
        {
            "Protocol": "-1",
            "To": [
                "0.0.0.0/0"
            ],
            "ToIpv6": []
        }
    ]
}
result of I3: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The metadata options and the root volume. The hop limit and the size are not in the code (`docs/design-decisions.md`, decisions 4 and 5). Keep the volume ID for step 10:

```bash
aws ec2 describe-instances --instance-ids "$ID" --query 'Reservations[0].Instances[0].{Metadata:MetadataOptions.{Endpoint:HttpEndpoint,Token:HttpTokens,HopLimit:HttpPutResponseHopLimit},RootVolumes:BlockDeviceMappings[].Ebs.VolumeId}' --output json
VOLUME=<volume-id>
aws ec2 describe-volumes --volume-ids "$VOLUME" --query 'Volumes[].{Type:VolumeType,SizeGiB:Size,Encrypted:Encrypted,State:State,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 2 block I4 -->
```text
$ aws ec2 describe-instances --instance-ids i-0d071b8ecbd161e2f --query 'Reservations[0].Instances[0].{Metadata:MetadataOptions.{Endpoint:HttpEndpoint,Token:HttpTokens,HopLimit:HttpPutResponseHopLimit},RootVolumes:BlockDeviceMappings[].Ebs.VolumeId}' --output json
{
    "Metadata": {
        "Endpoint": "enabled",
        "Token": "required",
        "HopLimit": 2
    },
    "RootVolumes": [
        "vol-0fd973981cc7ef0c3"
    ]
}
$ aws ec2 describe-volumes --volume-ids vol-0fd973981cc7ef0c3 --query 'Volumes[].{Type:VolumeType,SizeGiB:Size,Encrypted:Encrypted,State:State,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
[
    {
        "Type": "gp3",
        "SizeGiB": 8,
        "Encrypted": true,
        "State": "in-use",
        "DeletedWithInstance": true
    }
]
hop limit of the metadata service: 2; the code does not declare it
result of I4: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The tags of the instance, the security group and the root volume. Run it once for each ID:

```bash
aws ec2 describe-tags --filters Name=resource-id,Values=<resource-id> --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 2 block I5 -->
```text
$ aws ec2 describe-tags --filters Name=resource-id,Values=i-0d071b8ecbd161e2f --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-ec2-terraform-instance"
    ],
    [
        "Project",
        "tier2-ec2-terraform-instance"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-03bff8672e3d9df76 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-ec2-terraform-instance-sg"
    ],
    [
        "Project",
        "tier2-ec2-terraform-instance"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=vol-0fd973981cc7ef0c3 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Project",
        "tier2-ec2-terraform-instance"
    ],
    [
        "Tier",
        "tier2"
    ]
]
read in this order: the instance, the security group, the root volume; the root volume has no Name tag
result of I5: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

What the instance does not have, and the two values the code leaves to the subnet and the account (`docs/design-decisions.md`, decisions 2, 6 and 7):

```bash
aws ec2 describe-instances --instance-ids "$ID" --query 'Reservations[0].Instances[0].{KeyPair:KeyName,InstanceProfile:IamInstanceProfile,PublicAddress:PublicIpAddress}' --output json
aws ec2 describe-instance-credit-specifications --instance-ids "$ID" --query 'InstanceCreditSpecifications[0].CpuCredits' --output text
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 2 block I6 -->
```text
$ aws ec2 describe-instances --instance-ids i-0d071b8ecbd161e2f --query 'Reservations[0].Instances[0].{KeyPair:KeyName,InstanceProfile:IamInstanceProfile,PublicAddress:PublicIpAddress}' --output json
{
    "KeyPair": null,
    "InstanceProfile": null,
    "PublicAddress": "<PUBLIC_IP_A>"
}
$ aws ec2 describe-instance-credit-specifications --instance-ids i-0d071b8ecbd161e2f --query 'InstanceCreditSpecifications[0].CpuCredits' --output text
unlimited
CPU credit option: unlimited; the code does not declare it
result of I6: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 2, block I6.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each label and value was read there by the repository owner. They are a reader's guide; the evidence is the CLI checks.

> These pages show your account ID as **Owner** or **Owner ID**, and the public address of the instance. Do not share an image or a copy of them.

1. Open the Amazon EC2 console. In the left menu, under the heading **Instances**, choose **Instances**. The list shows, among others, the columns **Name**, **Instance ID**, **Instance state**, **Instance type**, **Status check** and **Availability Zone**. For `tier2-ec2-terraform-instance` they read `Running`, `t3.micro`, `3/3 checks passed` and `us-east-1c`.
2. Choose the instance ID. The page **Instance summary for** the instance shows at the top **VPC ID**, **Subnet ID**, **IAM role** with no value and **IMDSv2** `Required`. Below are the tabs **Details**, **Status and alarms**, **Monitoring**, **Security**, **Networking**, **Storage** and **Tags**.
3. In the **Details** tab, **Instance details** shows **AMI ID**, **AMI name** `al2023-ami-2023.12.20261219.0-kernel-6.18-x86_64`, **Key pair assigned at launch** with no value and **Credit specification** `unlimited`.
4. In the **Status and alarms** tab, **Status checks** shows **System status**, **Instance status** and **EBS status**, each `Check passed`. Check B1 of step 8 reads the first two.
5. In the **Networking** tab, **VPC ID**, **Subnet ID** and **Availability zone** `us-east-1c` are shown.
6. In the **Security** tab, **Inbound rules** says `No rules to display`. **Outbound rules** has one row: **Port range** `All`, **Protocol** `All`, **Destination** `0.0.0.0/0`, **Description** `All outbound traffic`.
7. In the **Storage** tab, **Block devices** lists one volume on `/dev/xvda`. Choose its volume ID. The list of volumes shows **Type** `gp3`, **Size** `8 GiB`, **Volume state** `In-use`, **Encryption** `Encrypted` and **KMS key alias** `aws/ebs`, and no **Name**. The same list is in the left menu under **Elastic Block Store**, **Volumes**. That the volume is deleted with the instance is read by the CLI check of the volume above.
8. In the **Tags** tab of the instance, **Key** and **Value** show `ManagedBy` = `terraform`, `Name` = `tier2-ec2-terraform-instance`, `Project` = `tier2-ec2-terraform-instance` and `Tier` = `tier2`.
9. In the **Security** tab, choose the security group. Its page shows **Security group name** `tier2-ec2-terraform-instance-sg`, **Inbound rules count** `0 Permission entries` and **Outbound rules count** `1 Permission entry`. The tab **Inbound rules** says `No security group rules found`. In the left menu the groups are under **Network & Security**, **Security Groups**. The tags of the group are read by the CLI check above.
10. For the console output, go back to the instance and choose **Actions**, **Monitor and troubleshoot**, **Get system log**. Look for the line that begins with `EC2-STARTUP-CHECK`.

### Via Terraform Output

```bash
terraform output
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
instance_id = "i-0d071b8ecbd161e2f"
public_ip = "<PUBLIC_IP_A>"
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## 8. Prove the Behavior

Three checks show, without a login, that the instance works and that it is closed. B1 proves that the instance came up: AWS reaches it, and its own system answers. The first command waits until both checks have passed:

```bash
aws ec2 wait instance-status-ok --instance-ids "$ID"
aws ec2 describe-instance-status --instance-ids "$ID" --query 'InstanceStatuses[0].{State:InstanceState.Name,System:SystemStatus.Status,Instance:InstanceStatus.Status}' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 3 block B1 -->
```text
$ aws ec2 describe-instance-status --instance-ids i-0d071b8ecbd161e2f --query 'InstanceStatuses[0].{State:InstanceState.Name,System:SystemStatus.Status,Instance:InstanceStatus.Status}' --output json
{
    "State": "running",
    "System": "ok",
    "Instance": "ok"
}
the command was repeated until both checks had passed; the last of 1 answers is shown
result of B1: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

B2 proves three things from inside: the startup script ran on Amazon Linux 2023, the instance reached an HTTPS endpoint, and its metadata service refuses a request without a token. Any status of the endpoint counts, because any status is an answer; 401 is the refusal. If the line is not there yet, wait a minute and read again:

```bash
aws ec2 get-console-output --instance-id "$ID" --latest --query Output --output text | grep -o 'EC2-STARTUP-CHECK.*'
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 3 block B2 -->
```text
$ aws ec2 get-console-output --instance-id i-0d071b8ecbd161e2f --latest --query Output --output text
EC2-STARTUP-CHECK os=amzn-2023 https_status=301 metadata_v1_status=401 attempts=1
of the console output only this text, from the label on, is kept
the startup script reached https://ec2.us-east-1.amazonaws.com/ over HTTPS and was answered with the status 301
a request to the metadata service without a token was answered with the status 401
result of B2: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

> The console output around that line can hold private addresses. The `grep` keeps only the text from the label on; do not share the rest.

B3 proves that port 22 cannot be reached from outside. The first command is the control: it shows that your machine can open a connection to port 22 at all. The second must not connect. `timeout` ends it after 10 seconds, and the exit code 124 says that no answer came:

```bash
ADDRESS=$(terraform output -raw public_ip)
timeout 10 bash -c '</dev/tcp/github.com/22' && echo "github.com: connected"
timeout 10 bash -c "</dev/tcp/$ADDRESS/22"; echo "instance: exit code $?"
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 3 block B3 -->
```text
request: one TCP connection to github.com, port 22, from the machine that ran this script
answer: connected
request: one TCP connection to <PUBLIC_IP_A>, port 22, from the same machine
answer: no answer within 10 seconds
result of B3: PASS
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

> Run B3 only after B1 has passed. An instance that is still starting gives no answer either, and then the check proves nothing. If the control does not connect, your own network blocks port 22, and the second line means nothing.

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see 4 addresses: the two resources, and the two data sources with `data.` in front. The two resources the state held in deployment-01, read directly after the apply, are in the output of step 6; the list read directly before the destroy is in the output of step 10.

---

## 10. Destroy the Infrastructure

Terminates the instance and deletes the security group. The root volume, the network interface and the public address go with the instance. This cannot be taken back:

```bash
terraform destroy
```

Expected output of the destroy:

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the command of this block after one typed yes given to the script
$ terraform destroy -input=false -no-color -auto-approve
Destroy complete! Resources: 2 destroyed.
resource addresses in the state directly before the destroy, 2, from terraform state list; the two data sources are left out:
  aws_instance.ec2_instance
  aws_security_group.ec2_security_group
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, the instance was read as terminated or absent and the security group as absent
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. The first command must answer `terminated`; AWS still shows a terminated instance for a short time ([How instance termination works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-termination-works.html)). Each of the others must return an empty list, `[]`:

```bash
aws ec2 describe-instances --instance-ids "$ID" --query 'Reservations[].Instances[].State.Name' --output text
aws ec2 describe-volumes --filters Name=volume-id,Values="$VOLUME" --query 'Volumes[].VolumeId' --output json
aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-ec2-terraform-instance-sg --query 'SecurityGroups[].GroupId' --output json
aws ec2 describe-instances --filters Name=tag:Project,Values=tier2-ec2-terraform-instance Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output json
aws ec2 describe-volumes --filters Name=tag:Project,Values=tier2-ec2-terraform-instance --query 'Volumes[].VolumeId' --output json
aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=<vpc-id> --query 'NetworkInterfaces[].NetworkInterfaceId' --output json
```

<!-- evidence: ec2-terraform-instance-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy; AWS still lists a terminated instance for a while
the instance i-0d071b8ecbd161e2f: terminated
its root volume vol-0fd973981cc7ef0c3: absent
its network interface eni-00e4fbdfed451e725: absent
a security group named tier2-ec2-terraform-instance-sg: absent
an instance that is not terminated, with the tag Project = tier2-ec2-terraform-instance: absent
a volume with the tag Project = tier2-ec2-terraform-instance: absent
an Elastic IP address in us-east-1: absent
an instance or a network interface in the default VPC, which stays, vpc-051cf3bacc1eff110: absent
the local state lists no resource: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent or terminated at the first read and were read again: none
result of the cleanup: PASS, nothing of this deployment is left running
```
*Source: `docs/evidence/ec2-terraform-instance-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> If something else of yours runs in the default VPC, the last command lists its network interfaces. They are not part of this project.

**Cost control:** this deployment was planned with rates read from the AWS Price List service for `us-east-1` before the apply: USD 0.0104 per hour for a `t3.micro` with Linux, USD 0.005 per hour for a public IPv4 address in use, and USD 0.08 per GB-month of gp3 storage. With 8 GiB and 730 hours to a month that is about USD 0.016 per hour, or about USD 0.39 for a day left running by mistake. Surplus CPU credits cost USD 0.05 per vCPU-hour, only above the baseline. Data transfer is not in these figures. Rates change, so read them again before you rely on them.

---

## Optional: Another Region, Type or Name

All variables can be overridden with the `-var` flag:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var="instance_type=t3.small" \
  -var="project_name=tier2-ec2-terraform-instance-dev" \
  -out=ec2-terraform-instance-deployment-01.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
aws_region    = "us-west-2"
instance_type = "t3.small"
project_name  = "tier2-ec2-terraform-instance-dev"
```

The apply takes the plan file and no `-var`; give the same values to `terraform destroy` again. Set `AWS_REGION` to the same Region for the AWS CLI. The cleanup of step 10 looks for the default project name; change it there if you change `project_name`.
