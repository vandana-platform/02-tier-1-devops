# Setup Guide: ALB Baseline

Step-by-step instructions to deploy, verify, and tear down the ALB Baseline using Terraform.

This module provisions an internet-facing Application Load Balancer with a security group, a target group and an HTTP listener in the default VPC. It demonstrates the way of a request from the internet to servers in two zones that nobody can reach directly, as Infrastructure as Code as part of the Networking Platform foundation. The test fixture is on in this guide, because without it nothing stands behind the load balancer.

Every output block below is real output of deployment-01, placed by a script from `docs/evidence/alb-baseline-deployment-01.txt` and followed by its source. The account ID is masked as `<AWS_ACCOUNT_ID>`, also inside each ARN. No public or private address of the load balancer or an instance was asked for or written. Resource IDs, the codes at the end of the ARNs and the DNS name are shown as they were and will differ in your account, and so can the image, because the code picks the newest one. The deployment's scripts added `-input=false` and `-no-color` to the plan and the apply, and `-input=false`, `-no-color` and `-auto-approve` to the destroy after a typed confirmation. The connection attempts of check B3 were made by the deployment's script itself, so that block holds lines that begin with the word request. The variables such as `$LB`, the check for a default VPC in step 2, the `grep` line of step 5, the loop and the `nc` lines of step 8 and the commands that confirm the cleanup in step 10 are this guide's way to the same reads; nobody ran them in this form in deployment-01.

---

## Prerequisites

| Requirement | Version / Notes |
|-------------|----------------|
| Terraform CLI | `>= 1.5.0`, [install guide](https://developer.hashicorp.com/terraform/install) |
| AWS provider | `~> 5.0`, locked at 5.100.0 by `.terraform.lock.hcl` |
| AWS CLI | Version 2, [install guide](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html) |
| AWS credentials | A profile for the account you deploy into, region `us-east-1` |
| A default VPC | One in the Region, with a default subnet in its first two zones. Not every account has one; step 2 shows how to see it and how to make one |
| `curl` and `nc` | For the behavior checks of step 8 |
| Permissions | In Elastic Load Balancing: create, describe, tag, change and delete a load balancer, a target group and a listener; register and deregister targets. In Amazon EC2: describe VPCs, subnets, zones, images, instances, volumes, network interfaces, security groups and tags; create, tag and delete a security group and set its rules; launch, tag and terminate an instance. In AWS KMS: use of the key for Amazon EBS. For the first load balancer of an account also creating its service-linked role |

---

## 1. Navigate to the Project

Navigate to the module directory:

```bash
cd 02-tier-1-devops/aws/system-02-networking-platform/02-infrastructure/stage-01-foundation/alb-baseline
```

---

## 2. Configure AWS Credentials

Verify that the correct AWS account is active, then see which VPC the project will use. It is the default VPC of the Region:

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=us-east-1
aws sts get-caller-identity --query Account --output text
aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[].VpcId' --output json
aws ec2 describe-subnets --filters Name=default-for-az,Values=true --query 'sort_by(Subnets,&AvailabilityZone)[].[AvailabilityZone,SubnetId,AvailableIpAddressCount]' --output text
```

The second-last command must return one VPC ID, and the last one a default subnet for each of the first two zones, with at least eight free addresses: a load balancer needs them to scale ([Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)). With no VPC the plan of step 5 stops; then make a default VPC, once for the Region ([Work with your default VPC and default subnets](https://docs.aws.amazon.com/vpc/latest/userguide/work-with-default-vpc.html)):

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

<!-- evidence: alb-baseline-deployment-01.txt section 1 block VERSIONS -->
```text
$ terraform version
Terraform v1.14.6
on linux_amd64
+ provider registry.terraform.io/hashicorp/aws v5.100.0
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 1, block VERSIONS.*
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
terraform plan -var enable_test_fixture=true -out=alb-baseline-deployment-01.tfplan
terraform show -no-color alb-baseline-deployment-01.tfplan | grep -E '^  # |^Plan:'
```

You should see **9 to add**: the four resources of the project and the five of the test fixture. Without the option the plan says 4 to add. Before you go on, read the plan in full with `terraform show alb-baseline-deployment-01.tfplan`: the one inbound rule from `0.0.0.0/0` on port 80, the two subnets, `drop_invalid_header_fields` true, no public address on the instances, and the image ID.

> A saved plan can hold sensitive values and is never committed; the repository ignores `*.tfplan`. If any command writes the state after the plan is saved, plan again before applying.

---

## 6. Apply the Infrastructure

Applies the saved plan. Terraform does not ask again, because it takes the plan file as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). **From here on it costs money, and port 80 of the load balancer is open to the internet.** Creating the load balancer takes some minutes, and nothing seems to happen meanwhile:

```bash
terraform apply alb-baseline-deployment-01.tfplan
```

Expected output of the apply:

<!-- evidence: alb-baseline-deployment-01.txt section 1 block APPLY -->
```text
$ terraform apply -input=false -no-color alb-baseline-deployment-01.tfplan
Apply complete! Resources: 9 added, 0 changed, 0 destroyed.
resource addresses in the state directly after the apply, 9, from terraform state list; the data sources are left out:
  aws_instance.fixture[0]
  aws_instance.fixture[1]
  aws_lb.main
  aws_lb_listener.http
  aws_lb_target_group.main
  aws_lb_target_group_attachment.fixture[0]
  aws_lb_target_group_attachment.fixture[1]
  aws_security_group.alb_sg
  aws_security_group.fixture[0]
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 1, block APPLY.*
<!-- /evidence -->

> If the apply fails or is interrupted, some resources can already exist. Run `terraform destroy -var enable_test_fixture=true` to remove what the state lists. A load balancer or an instance that AWS was making at that moment can exist without being in the state; section 6 of `docs/troubleshooting.md` shows how to find it.

---

## 7. Verify the Load Balancer in AWS

### Via AWS CLI

Set the values the commands of this guide need, then read the load balancer and its subnets:

```bash
LB=$(terraform output -raw alb_arn)
TG=$(terraform output -raw target_group_arn)
SG=$(terraform output -raw alb_security_group_id)
aws elbv2 describe-load-balancers --load-balancer-arns "$LB" --query 'LoadBalancers[0].{Name:LoadBalancerName,State:State.Code,Scheme:Scheme,Type:Type,Vpc:VpcId,Zones:sort_by(AvailabilityZones,&ZoneName)[].{Zone:ZoneName,Subnet:SubnetId},SecurityGroups:SecurityGroups,DnsName:DNSName}' --output json
aws ec2 describe-subnets --subnet-ids <subnet-id> <subnet-id> --query 'sort_by(Subnets,&AvailabilityZone)[].{Subnet:SubnetId,Zone:AvailabilityZone,DefaultForItsZone:DefaultForAz,Vpc:VpcId}' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 2 block I1 -->
```text
$ aws elbv2 describe-load-balancers --load-balancer-arns arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda --query 'LoadBalancers[0].{Name:LoadBalancerName,State:State.Code,Scheme:Scheme,Type:Type,Vpc:VpcId,Zones:sort_by(AvailabilityZones,&ZoneName)[].{Zone:ZoneName,Subnet:SubnetId},SecurityGroups:SecurityGroups,DnsName:DNSName}' --output json
{
    "Name": "tier2-alb-baseline-alb",
    "State": "active",
    "Scheme": "internet-facing",
    "Type": "application",
    "Vpc": "vpc-051cf3bacc1eff110",
    "Zones": [
        {
            "Zone": "us-east-1a",
            "Subnet": "subnet-018a598ba9c44d495"
        },
        {
            "Zone": "us-east-1b",
            "Subnet": "subnet-0dcf8f5eaecd2e1d5"
        }
    ],
    "SecurityGroups": [
        "sg-0bf0dbdaa1e779f77"
    ],
    "DnsName": "tier2-alb-baseline-alb-511369086.us-east-1.elb.amazonaws.com"
}
$ aws ec2 describe-subnets --subnet-ids subnet-018a598ba9c44d495 subnet-0dcf8f5eaecd2e1d5 --query 'sort_by(Subnets,&AvailabilityZone)[].{Subnet:SubnetId,Zone:AvailabilityZone,DefaultForItsZone:DefaultForAz,Vpc:VpcId}' --output json
[
    {
        "Subnet": "subnet-018a598ba9c44d495",
        "Zone": "us-east-1a",
        "DefaultForItsZone": true,
        "Vpc": "vpc-051cf3bacc1eff110"
    },
    {
        "Subnet": "subnet-0dcf8f5eaecd2e1d5",
        "Zone": "us-east-1b",
        "DefaultForItsZone": true,
        "Vpc": "vpc-051cf3bacc1eff110"
    }
]
result of I1: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 2, block I1.*
<!-- /evidence -->

The listener. There must be exactly one (`docs/design-decisions.md`, decision 2):

```bash
aws elbv2 describe-listeners --load-balancer-arn "$LB" --query 'Listeners[].{Listener:ListenerArn,Port:Port,Protocol:Protocol,Actions:DefaultActions[].{Type:Type,TargetGroup:TargetGroupArn}}' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 2 block I2 -->
```text
$ aws elbv2 describe-listeners --load-balancer-arn arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda --query 'Listeners[].{Listener:ListenerArn,Port:Port,Protocol:Protocol,Actions:DefaultActions[].{Type:Type,TargetGroup:TargetGroupArn}}' --output json
[
    {
        "Listener": "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:listener/app/tier2-alb-baseline-alb/ad12fb5ee184bdda/795d70fea11f633b",
        "Port": 80,
        "Protocol": "HTTP",
        "Actions": [
            {
                "Type": "forward",
                "TargetGroup": "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da"
            }
        ]
    }
]
result of I2: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 2, block I2.*
<!-- /evidence -->

The target group with its health check, and the health of both targets. A new target is `initial` first; wait and read again until both are `healthy`:

```bash
aws elbv2 describe-target-groups --target-group-arns "$TG" --query 'TargetGroups[0].{Name:TargetGroupName,Protocol:Protocol,Port:Port,TargetType:TargetType,Vpc:VpcId,HealthCheck:{Enabled:HealthCheckEnabled,Path:HealthCheckPath,IntervalSeconds:HealthCheckIntervalSeconds,TimeoutSeconds:HealthCheckTimeoutSeconds,Healthy:HealthyThresholdCount,Unhealthy:UnhealthyThresholdCount}}' --output json
aws elbv2 describe-target-health --target-group-arn "$TG" --query 'sort_by(TargetHealthDescriptions,&Target.Id)[].{Instance:Target.Id,Port:Target.Port,State:TargetHealth.State}' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 2 block I3 -->
```text
$ aws elbv2 describe-target-groups --target-group-arns arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da --query 'TargetGroups[0].{Name:TargetGroupName,Protocol:Protocol,Port:Port,TargetType:TargetType,Vpc:VpcId,HealthCheck:{Enabled:HealthCheckEnabled,Path:HealthCheckPath,IntervalSeconds:HealthCheckIntervalSeconds,TimeoutSeconds:HealthCheckTimeoutSeconds,Healthy:HealthyThresholdCount,Unhealthy:UnhealthyThresholdCount}}' --output json
{
    "Name": "tier2-alb-baseline-tg",
    "Protocol": "HTTP",
    "Port": 80,
    "TargetType": "instance",
    "Vpc": "vpc-051cf3bacc1eff110",
    "HealthCheck": {
        "Enabled": true,
        "Path": "/",
        "IntervalSeconds": 30,
        "TimeoutSeconds": 5,
        "Healthy": 2,
        "Unhealthy": 3
    }
}
$ aws elbv2 describe-target-health --target-group-arn arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da --query 'sort_by(TargetHealthDescriptions,&Target.Id)[].{Instance:Target.Id,Port:Target.Port,State:TargetHealth.State}' --output json
[
    {
        "Instance": "i-00e5eb7a7360964ae",
        "Port": 80,
        "State": "healthy"
    },
    {
        "Instance": "i-0ea5b6815ac73aa4f",
        "Port": 80,
        "State": "healthy"
    }
]
read 1 time(s) until the load balancer was active and both targets were healthy
result of I3: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 2, block I3.*
<!-- /evidence -->

The rules of both security groups. The fixture's group must name the load balancer's group and no address range (`docs/design-decisions.md`, decisions 3 and 8):

```bash
aws ec2 describe-security-groups --group-ids "$SG" <fixture-group-id> --query 'sort_by(SecurityGroups,&GroupName)[].{Group:GroupId,Name:GroupName,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
aws ec2 describe-vpcs --vpc-ids <vpc-id> --query 'Vpcs[0].{Vpc:VpcId,Default:IsDefault,Range:CidrBlock}' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 2 block I4 -->
```text
$ aws ec2 describe-security-groups --group-ids sg-0bf0dbdaa1e779f77 sg-0d09c22921b99a813 --query 'sort_by(SecurityGroups,&GroupName)[].{Group:GroupId,Name:GroupName,Inbound:IpPermissions[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId},Outbound:IpPermissionsEgress[].{Protocol:IpProtocol,From:FromPort,To:ToPort,Ranges:IpRanges[].CidrIp,Ipv6Ranges:Ipv6Ranges[].CidrIpv6,PrefixLists:PrefixListIds[].PrefixListId,Groups:UserIdGroupPairs[].GroupId}}' --output json
[
    {
        "Group": "sg-0bf0dbdaa1e779f77",
        "Name": "tier2-alb-baseline-alb-sg",
        "Inbound": [
            {
                "Protocol": "tcp",
                "From": 80,
                "To": 80,
                "Ranges": [
                    "0.0.0.0/0"
                ],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": []
            }
        ],
        "Outbound": [
            {
                "Protocol": "tcp",
                "From": 80,
                "To": 80,
                "Ranges": [
                    "172.31.0.0/16"
                ],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": []
            }
        ]
    },
    {
        "Group": "sg-0d09c22921b99a813",
        "Name": "tier2-alb-baseline-fixture-sg",
        "Inbound": [
            {
                "Protocol": "tcp",
                "From": 80,
                "To": 80,
                "Ranges": [],
                "Ipv6Ranges": [],
                "PrefixLists": [],
                "Groups": [
                    "sg-0bf0dbdaa1e779f77"
                ]
            }
        ],
        "Outbound": []
    }
]
$ aws ec2 describe-vpcs --vpc-ids vpc-051cf3bacc1eff110 --query 'Vpcs[0].{Vpc:VpcId,Default:IsDefault,Range:CidrBlock}' --output json
{
    "Vpc": "vpc-051cf3bacc1eff110",
    "Default": true,
    "Range": "172.31.0.0/16"
}
result of I4: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 2, block I4.*
<!-- /evidence -->

The tags. The load balancer, the target group and the listener are read by ARN in one call, everything else by ID, one call for each:

```bash
aws elbv2 describe-tags --resource-arns "$LB" "$TG" <listener-arn> --query 'TagDescriptions[].{Resource:ResourceArn,Tags:sort_by(Tags,&Key)[].[Key,Value]}' --output json
aws ec2 describe-tags --filters Name=resource-id,Values=<resource-id> --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 2 block I5 -->
```text
$ aws elbv2 describe-tags --resource-arns arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:listener/app/tier2-alb-baseline-alb/ad12fb5ee184bdda/795d70fea11f633b --query 'TagDescriptions[].{Resource:ResourceArn,Tags:sort_by(Tags,&Key)[].[Key,Value]}' --output json
[
    {
        "Resource": "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda",
        "Tags": [
            [
                "ManagedBy",
                "terraform"
            ],
            [
                "Name",
                "tier2-alb-baseline-alb"
            ],
            [
                "Project",
                "tier2-alb-baseline"
            ],
            [
                "Tier",
                "tier2"
            ]
        ]
    },
    {
        "Resource": "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da",
        "Tags": [
            [
                "ManagedBy",
                "terraform"
            ],
            [
                "Name",
                "tier2-alb-baseline-tg"
            ],
            [
                "Project",
                "tier2-alb-baseline"
            ],
            [
                "Tier",
                "tier2"
            ]
        ]
    },
    {
        "Resource": "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:listener/app/tier2-alb-baseline-alb/ad12fb5ee184bdda/795d70fea11f633b",
        "Tags": [
            [
                "ManagedBy",
                "terraform"
            ],
            [
                "Name",
                "tier2-alb-baseline-http"
            ],
            [
                "Project",
                "tier2-alb-baseline"
            ],
            [
                "Tier",
                "tier2"
            ]
        ]
    }
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-0bf0dbdaa1e779f77 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-alb-baseline-alb-sg"
    ],
    [
        "Project",
        "tier2-alb-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=sg-0d09c22921b99a813 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-alb-baseline-fixture-sg"
    ],
    [
        "Project",
        "tier2-alb-baseline"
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
$ aws ec2 describe-tags --filters Name=resource-id,Values=i-0ea5b6815ac73aa4f --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-alb-baseline-fixture-1"
    ],
    [
        "Project",
        "tier2-alb-baseline"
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
$ aws ec2 describe-tags --filters Name=resource-id,Values=i-00e5eb7a7360964ae --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Name",
        "tier2-alb-baseline-fixture-2"
    ],
    [
        "Project",
        "tier2-alb-baseline"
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
$ aws ec2 describe-tags --filters Name=resource-id,Values=vol-05a5d4d741583d824 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Project",
        "tier2-alb-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
$ aws ec2 describe-tags --filters Name=resource-id,Values=vol-069479db84676c325 --query 'sort_by(Tags,&Key)[].[Key,Value]' --output json
[
    [
        "ManagedBy",
        "terraform"
    ],
    [
        "Project",
        "tier2-alb-baseline"
    ],
    [
        "Tier",
        "tier2"
    ]
]
read in this order: the load balancer, the target group and the listener; the two security groups; the two instances; their two root volumes, which have no Name tag
result of I5: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 2, block I5.*
<!-- /evidence -->

The settings of the load balancer that are a decision (`docs/design-decisions.md`, decisions 4, 5 and 6), and what the two instances do not have. Keep the volume IDs for step 10:

```bash
aws elbv2 describe-load-balancer-attributes --load-balancer-arn "$LB" --query 'sort_by(Attributes[?Key==`access_logs.s3.enabled` || Key==`deletion_protection.enabled` || Key==`routing.http.drop_invalid_header_fields.enabled`],&Key)[].[Key,Value]' --output json
aws ec2 describe-instances --instance-ids <instance-id> <instance-id> --query 'sort_by(Reservations[].Instances[],&Placement.AvailabilityZone)[].{Instance:InstanceId,State:State.Name,Type:InstanceType,Image:ImageId,Zone:Placement.AvailabilityZone,PublicAddress:PublicIpAddress,KeyPair:KeyName,InstanceProfile:IamInstanceProfile,MetadataToken:MetadataOptions.HttpTokens}' --output json
aws ec2 describe-volumes --filters Name=attachment.instance-id,Values=<instance-id>,<instance-id> --query 'sort_by(Volumes,&AvailabilityZone)[].{Volume:VolumeId,Instance:Attachments[0].InstanceId,Type:VolumeType,Encrypted:Encrypted,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 2 block I6 -->
```text
$ aws elbv2 describe-load-balancer-attributes --load-balancer-arn arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda --query 'sort_by(Attributes[?Key==`access_logs.s3.enabled` || Key==`deletion_protection.enabled` || Key==`routing.http.drop_invalid_header_fields.enabled`],&Key)[].[Key,Value]' --output json
[
    [
        "access_logs.s3.enabled",
        "false"
    ],
    [
        "deletion_protection.enabled",
        "false"
    ],
    [
        "routing.http.drop_invalid_header_fields.enabled",
        "true"
    ]
]
$ aws ec2 describe-instances --instance-ids i-0ea5b6815ac73aa4f i-00e5eb7a7360964ae --query 'sort_by(Reservations[].Instances[],&Placement.AvailabilityZone)[].{Instance:InstanceId,State:State.Name,Type:InstanceType,Image:ImageId,Zone:Placement.AvailabilityZone,PublicAddress:PublicIpAddress,KeyPair:KeyName,InstanceProfile:IamInstanceProfile,MetadataToken:MetadataOptions.HttpTokens}' --output json
[
    {
        "Instance": "i-0ea5b6815ac73aa4f",
        "State": "running",
        "Type": "t3.micro",
        "Image": "ami-03bb220679d2049ac",
        "Zone": "us-east-1a",
        "PublicAddress": null,
        "KeyPair": null,
        "InstanceProfile": null,
        "MetadataToken": "required"
    },
    {
        "Instance": "i-00e5eb7a7360964ae",
        "State": "running",
        "Type": "t3.micro",
        "Image": "ami-03bb220679d2049ac",
        "Zone": "us-east-1b",
        "PublicAddress": null,
        "KeyPair": null,
        "InstanceProfile": null,
        "MetadataToken": "required"
    }
]
$ aws ec2 describe-volumes --filters Name=attachment.instance-id,Values=i-0ea5b6815ac73aa4f,i-00e5eb7a7360964ae --query 'sort_by(Volumes,&AvailabilityZone)[].{Volume:VolumeId,Instance:Attachments[0].InstanceId,Type:VolumeType,Encrypted:Encrypted,DeletedWithInstance:Attachments[0].DeleteOnTermination}' --output json
[
    {
        "Volume": "vol-05a5d4d741583d824",
        "Instance": "i-0ea5b6815ac73aa4f",
        "Type": "gp3",
        "Encrypted": true,
        "DeletedWithInstance": true
    },
    {
        "Volume": "vol-069479db84676c325",
        "Instance": "i-00e5eb7a7360964ae",
        "Type": "gp3",
        "Encrypted": true,
        "DeletedWithInstance": true
    }
]
result of I6: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 2, block I6.*
<!-- /evidence -->

### Via AWS Console

These steps were followed on screen during deployment-01, while the resources existed, and each label and value was read there by the repository owner. They are a reader's guide; the evidence is the CLI checks. Every path starts in the left menu of the Amazon EC2 console.

> These pages show your account ID: in every ARN, in the column and the field **Owner** of a security group, and hidden in the links of copied text. The page of an instance also shows its private address. Do not share an image or a copy of them.

1. **The load balancer.** Go to **Load Balancing**, **Load Balancers**, tab **Elastic Load Balancing**. Look for the row `tier2-alb-baseline-alb`: **State** `Active`, **Type** `application`, **Scheme** `Internet-facing`, **Availability Zones** `2 Availability Zones`.
2. **Its details.** Select the box in front of the row. The lower part of the page opens on the tab **Details**. Look for **Load balancer type** `Application`, **Status** `Active`, **VPC**, the two subnets under **Availability Zones**, and **DNS name**.
3. **The listener.** Go to the tab **Listeners and rules**. Look for one row: **Protocol:Port** `HTTP:80`, **Default action** `Forward to target group` with `tier2-alb-baseline-tg`. No second row means that nothing answers on port 443.
4. **The zones.** Go to the tab **Network mapping**. Look for `us-east-1a` and `us-east-1b`, each with its **Subnet**.
5. **Its security group.** Go to the tab **Security**. Look for one group, `tier2-alb-baseline-alb-sg`, with one inbound and one outbound permission entry.
6. **Its settings.** Go to the tab **Attributes**. Look for **Drop invalid header fields** `On` under **Packet handling**, **Deletion protection** `Off` under **Protection**, and **Access logs - legacy** `Off` under **Logging**.
7. **Its tags.** Go to the tab **Tags**. Look for `ManagedBy` = `terraform`, `Name` = `tier2-alb-baseline-alb`, `Project` = `tier2-alb-baseline` and `Tier` = `tier2`.
8. **The targets.** Go to **Load Balancing**, **Target Groups**, and choose `tier2-alb-baseline-tg`. Look at the top for **Target type** `Instance`, **Total targets** 2 and **Healthy** 2. In the tab **Targets**, **Registered targets** has two rows, one in each zone, both on **Port** 80 with **Health status** `Healthy`.
9. **The health check.** Go to the tab **Health checks**. Look for **Protocol** `HTTP`, **Path** `/`, **Healthy threshold** `2 consecutive health check successes`, **Unhealthy threshold** `3 consecutive health check failures`, **Timeout** `5 seconds`, **Interval** `30 seconds` and **Success codes** `200`. The tab **Tags** shows the same four keys, with the name of the target group.
10. **The rules of the load balancer's group.** Go to **Network & Security**, **Security Groups**, and choose the ID in the row `tier2-alb-baseline-alb-sg`. In the tab **Inbound rules** look for one row: `HTTP`, `TCP`, port range `80`, **Source** `0.0.0.0/0`. In the tab **Outbound rules** look for one row: `HTTP`, `TCP`, `80`, **Destination** `172.31.0.0/16`, the range of the default VPC.
11. **The rules of the fixture's group.** Go back to the list and choose the ID in the row `tier2-alb-baseline-fixture-sg`. In **Inbound rules** the **Source** is the load balancer's group and no address range. **Outbound rules** says `No security group rules found`. The tab **Tags** shows five tags, `Role` = `test-fixture` among them.
12. **The instances.** Go to **Instances**, **Instances**. Look for two rows, `Running`, `t3.micro`, `3/3 checks passed`, one in each zone, with nothing under **Public IPv4 DNS** and **Elastic IP**.
13. **One instance.** Choose an instance ID. In the summary look for **IMDSv2** `Required`, and for no value at **Public IPv4 address** and **IAM role**. In the tab **Storage**, table **Block devices**, look for one volume of size 8, encrypted `Yes`; scroll the table to the right for **Delete on termination** `Yes`. That the volume is gp3 is read by the CLI check above.

### Via Terraform Output

```bash
terraform output
```

<!-- evidence: alb-baseline-deployment-01.txt section 1 block OUTPUTS -->
```text
$ terraform output -no-color
alb_arn = "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:loadbalancer/app/tier2-alb-baseline-alb/ad12fb5ee184bdda"
alb_dns_name = "tier2-alb-baseline-alb-511369086.us-east-1.elb.amazonaws.com"
alb_security_group_id = "sg-0bf0dbdaa1e779f77"
target_group_arn = "arn:aws:elasticloadbalancing:us-east-1:<AWS_ACCOUNT_ID>:targetgroup/tier2-alb-baseline-tg/9ff71853e914f8da"
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 1, block OUTPUTS.*
<!-- /evidence -->

---

## 8. Prove the Behavior

Three checks show that the load balancer works and that it offers one port only. B1 proves that a request from the internet reaches a target and comes back. The page is one line of the test fixture:

```bash
NAME=$(terraform output -raw alb_dns_name)
curl -s --max-time 10 -w 'status %{http_code}\n' "http://$NAME/"
```

<!-- evidence: alb-baseline-deployment-01.txt section 3 block B1 -->
```text
$ curl -s --max-time 10 -w 'status %{http_code}\n' http://tier2-alb-baseline-alb-511369086.us-east-1.elb.amazonaws.com/
ALB-FIXTURE zone=us-east-1b
status 200
the request was made 1 time(s); the last answer is shown
result of B1: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 3, block B1.*
<!-- /evidence -->

B2 proves that instances of both zones answer. The load balancer goes round the healthy targets by default ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)), so a few requests are enough to see both names:

```bash
for i in $(seq 20); do curl -s --max-time 10 "http://$NAME/"; done | sort | uniq -c
```

<!-- evidence: alb-baseline-deployment-01.txt section 3 block B2 -->
```text
the command of B1, run 20 times one after the other
answers with status 200 and the line of the fixture: 20 of 20
answers from zone us-east-1a: 11
answers from zone us-east-1b: 9
result of B2: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 3, block B2.*
<!-- /evidence -->

> The split between the zones is what this run showed. It is not promised, and it can be different each time. What counts is that both zones appear.

B3 proves that nothing answers on port 443. Port 80 is the control: it shows that your machine reaches the load balancer at all. `nc -z` opens a connection and closes it again, and `-w 10` gives up after 10 seconds:

```bash
nc -z -w 10 "$NAME" 80; echo "port 80: exit code $?"
nc -z -w 10 "$NAME" 443; echo "port 443: exit code $?"
```

<!-- evidence: alb-baseline-deployment-01.txt section 3 block B3 -->
```text
addresses the DNS name gave: 2; none is shown
request: one TCP connection to port 80 of each of them; answers: connected, connected
request: one TCP connection to port 443 of each of them, time limit 10 seconds; answers: no answer, no answer
result of B3: PASS
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 3, block B3.*
<!-- /evidence -->

> Port 80 must end with exit code 0 and port 443 with another one. If port 80 does not connect either, the second line proves nothing: the DNS name may be too new for your resolver, or your own network blocks the way.

---

## 9. Review Terraform State

Inspect the local state to confirm all resources are tracked:

```bash
terraform state list
```

You should see the nine resources, and the data sources with `data.` in front. The nine the state held in deployment-01, read directly after the apply, are in the output of step 6; the list read directly before the destroy is in the output of step 10.

---

## 10. Destroy the Infrastructure

Deletes the load balancer with its listener, the target group, both instances with their volumes, and both security groups. The DNS name stops working and does not come back. This cannot be taken back:

```bash
terraform destroy -var enable_test_fixture=true
```

Expected output of the destroy:

<!-- evidence: alb-baseline-deployment-01.txt section 4 block DESTROY -->
```text
the destroy script ran the command of this block after one typed yes given to the script
$ terraform destroy -input=false -no-color -auto-approve -var enable_test_fixture=true
Destroy complete! Resources: 9 destroyed.
resource addresses in the state directly before the destroy, 9, from terraform state list; the data sources are left out:
  aws_instance.fixture[0]
  aws_instance.fixture[1]
  aws_lb.main
  aws_lb_listener.http
  aws_lb_target_group.main
  aws_lb_target_group_attachment.fixture[0]
  aws_lb_target_group_attachment.fixture[1]
  aws_security_group.alb_sg
  aws_security_group.fixture[0]
the list after the apply and the list before the destroy hold the same addresses: yes
read back after the destroy: the state lists no resource, and nothing of this project's names or with its tag was found in the account
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 4, block DESTROY.*
<!-- /evidence -->

Then confirm that nothing is left. The first two commands must end with `LoadBalancerNotFound` and `TargetGroupNotFound`. The instances must read `terminated`; AWS still shows a terminated instance for a short time ([How instance termination works](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/how-ec2-instance-termination-works.html)). Each of the others must return an empty list, `[]`:

```bash
aws elbv2 describe-load-balancers --names tier2-alb-baseline-alb --query 'LoadBalancers[].LoadBalancerName' --output json
aws elbv2 describe-target-groups --names tier2-alb-baseline-tg --query 'TargetGroups[].TargetGroupName' --output json
aws ec2 describe-instances --instance-ids <instance-id> <instance-id> --query 'Reservations[].Instances[].State.Name' --output text
aws ec2 describe-security-groups --filters Name=group-name,Values=tier2-alb-baseline-alb-sg,tier2-alb-baseline-fixture-sg --query 'SecurityGroups[].GroupId' --output json
aws ec2 describe-volumes --filters Name=tag:Project,Values=tier2-alb-baseline --query 'Volumes[].VolumeId' --output json
aws ec2 describe-network-interfaces --filters Name=vpc-id,Values=<vpc-id> --query 'NetworkInterfaces[].NetworkInterfaceId' --output json
```

<!-- evidence: alb-baseline-deployment-01.txt section 4 block CLEANUP -->
```text
each line is one read-only check of the account after the destroy; AWS still lists a terminated instance for a while
a load balancer named tier2-alb-baseline-alb: absent
a target group named tier2-alb-baseline-tg: absent
a security group named tier2-alb-baseline-alb-sg: absent
a security group named tier2-alb-baseline-fixture-sg: absent
the instance i-0ea5b6815ac73aa4f: terminated
the instance i-00e5eb7a7360964ae: terminated
its root volume vol-05a5d4d741583d824: absent
its root volume vol-069479db84676c325: absent
an instance that is not terminated, with the tag Project = tier2-alb-baseline: absent
a volume with the tag Project = tier2-alb-baseline: absent
an Elastic IP address in us-east-1: absent
any resource of us-east-1 with the tag Project = tier2-alb-baseline; the tag service still lists 4, each read as gone by its own call: absent
an instance or a network interface in the default VPC, which stays, vpc-051cf3bacc1eff110: absent
the local state lists no resource: yes
main cost items running in us-east-1, by plat-aws-check.py: none
checks that were not absent or terminated at the first read and were read again: none
result of the cleanup: PASS, nothing of this deployment is left running
```
*Source: `docs/evidence/alb-baseline-deployment-01.txt`, section 4, block CLEANUP.*
<!-- /evidence -->

> The network interfaces of a load balancer are made by AWS and are not in the state. If the last command still lists one right after the destroy, wait a few minutes and read again. If something else of yours runs in the default VPC, it lists that as well.

**Cost control:** this deployment was planned with rates read from the AWS Price List service for `us-east-1` before the apply: USD 0.0225 per hour for the load balancer, USD 0.008 per hour for each capacity unit it uses, USD 0.005 per hour for each public IPv4 address, USD 0.0104 per hour for each `t3.micro` with Linux, and USD 0.08 per GB-month of gp3 storage. With one capacity unit, two addresses, two instances and 16 GiB, and 730 hours to a month, that is about USD 0.063 per hour, or about USD 1.51 for a day left running by mistake. Surplus CPU credits cost USD 0.05 per vCPU-hour, only above the baseline. Data sent to the internet is not in these figures. A part of an hour of a load balancer is billed as a full hour ([Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)). Rates change, so read them again before you rely on them.

---

## Optional: Another Region or Name, or No Test Fixture

All variables can be overridden with the `-var` flag. Without `enable_test_fixture` you get the four resources of the project and nothing behind them:

```bash
terraform plan \
  -var="aws_region=us-west-2" \
  -var="project_name=tier2-alb-baseline-dev" \
  -out=alb-baseline-deployment-01.tfplan
```

Alternatively, create a `terraform.tfvars` file, which the repository's `.gitignore` excludes:

```hcl
aws_region          = "us-west-2"
project_name        = "tier2-alb-baseline-dev"
enable_test_fixture = true
```

The apply takes the plan file and no `-var`; give the same values to `terraform destroy` again. Set `AWS_REGION` to the same Region for the AWS CLI. The name of a load balancer may have 32 characters at most ([Create an Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html)), and the code adds four to `project_name`. The cleanup of step 10 looks for the default names; change them there if you change `project_name`.
