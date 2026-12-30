# Interview Questions: ALB Baseline

DevOps-level interview questions on Application Load Balancers, their listeners, target groups, health checks and network access, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/alb-baseline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational Load Balancing Concepts

**Q1. What does a load balancer do, and what does this project create?**

It is the single address clients talk to, and it spreads their requests over several servers and leaves out the ones that do not answer. This project creates four resources in `main.tf`: an internet-facing Application Load Balancer, its security group, a target group and a listener. It reads the default VPC, two zones and their default subnets and does not create them. A test fixture of five more resources stood behind it in the deployment (evidence section 1, block APPLY) and is off by default (`docs/design-decisions.md`, decision 8).

---

**Q2. Load balancer, listener, rule, target group, target: how do they fit together?**

A listener is a process on the load balancer that checks for connection requests on one protocol and port ([Listeners for your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-listeners.html)). Its rules decide what happens with a request, and the default rule is the one that is always there. A `forward` action names a target group, and the target group holds the targets and knows which are healthy. Here it is one of each: a listener for HTTP on port 80, its default rule, and one target group (evidence section 2, blocks I2 and I3).

**One Request, Four Parts**

```mermaid
flowchart LR
    C[Client] -->|HTTP, port 80| L[Listener]
    L -->|default action: forward| T[Target group]
    T --> A[Instance in us-east-1a]
    T --> B[Instance in us-east-1b]
```

---

**Q3. Application, Network or Gateway Load Balancer: how do you choose?**

By what has to be understood on the way. An Application Load Balancer reads HTTP: it evaluates rules and then picks a target. A Network Load Balancer works on connections and picks by a flow hash, so one TCP connection stays with one target. A Gateway Load Balancer hands traffic to appliances such as firewalls ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). This project serves web requests, so `main.tf` says `load_balancer_type = "application"`. If the targets must receive encrypted traffic untouched, AWS points to a Network Load Balancer with a TCP listener ([Create an HTTPS listener for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html)).

---

**Q4. Why does an Application Load Balancer need two Availability Zones?**

Because it is meant to survive the loss of one. AWS puts a node into each zone you enable and asks for at least two ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). `main.tf` takes the first two standard zones by name and the default subnet of each (`docs/design-decisions.md`, decision 1). In deployment-01 those were `us-east-1a` and `us-east-1b` (evidence section 2, block I1). A second zone helps only if targets are there too, so the test fixture has one instance in each.

---

**Q5. What is the difference between internet-facing and internal?**

The addresses of its nodes. An internet-facing load balancer has public ones, and its DNS name resolves to them; an internal one has private ones only. Both reach their targets over private addresses, so the targets need no public address in either case ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). Here `internal = false` in `main.tf`, and the two instances behind it have no public address (evidence section 2, block I6).

---

**Q6. Why do you give clients the DNS name and not an IP address?**

Because the addresses can change. AWS scales the load balancer with its traffic and updates the DNS entry, which has a time to live of 60 seconds ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). Somebody who writes down an address loses the service at the next change. The output `alb_dns_name` in `outputs.tf` is therefore the one value a user of this project needs. For a name of your own, a DNS record points at it. An Application Load Balancer takes no Elastic IP address ([CreateLoadBalancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateLoadBalancer.html)).

---

## Listeners and Routing

**Q7. How does the load balancer choose the target for a request?**

In two steps. The listener rules are evaluated in priority order, and the rule that matches names the target group; then a healthy target is picked from it, by round robin unless something else is set ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). This project has only the default rule and does not set the algorithm (`docs/design-decisions.md`, decision 7).

---

**Q8. In the test 11 answers came from one zone and 9 from the other. Why not 10 and 10?**

Because nobody promised it. What the check asked was that all 20 requests are answered and that both zones appear, and that is what it showed (evidence section 3, block B2). The load balancer has a node in each zone, a client picks one of the addresses DNS returns ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)), and other clients on the internet can send requests at the same time. A pass rule of 10 and 10 would test chance. What I would watch over days is a lasting tilt.

---

**Q9. What is cross-zone load balancing, and what would change without it?**

With it each node spreads its requests over the targets of all zones; without it only over those of its own. For an Application Load Balancer it is always on at the level of the load balancer and can be turned off for a target group ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). It matters when the zones are unequal.

| 2 targets in one zone, 8 in the other | Share of each target in the small zone | Share of each target in the large zone |
|---|---|---|
| Cross-zone on | 10 percent | 10 percent |
| Cross-zone off | 25 percent | 6.25 percent |

The numbers are the example of the page ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)). This project has one target in each zone (`fixture.tf`), so both ways would give each about half.

---

**Q10. How would you send `/api` to one service and everything else to another?**

With a listener rule. Each service gets a target group with its own health check. A rule with the condition `path-pattern` forwards `/api/*` to the first, and the default rule keeps the rest. Rules are evaluated from the lowest number up, and conditions can also look at the host name, the method or the source address ([Listener rules for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/listener-rules.html)). In this project it would be an `aws_lb_listener_rule` beside the listener in `main.tf`; today the default action is all there is.

```mermaid
flowchart TD
    R[Request] --> P{Rule 10: path is /api/*}
    P -->|yes| A[Target group api]
    P -->|no| D[Default rule: target group web]
```

---

## Target Groups and Health Checks

**Q11. What is a target group, and which target types are there?**

A named set of targets with one protocol, one port and one health check. A target is registered by instance ID, by IP address, or as a Lambda function ([Target groups for your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-target-groups.html)). `main.tf` does not name the type, so it is `instance`, the default of the provider ([aws_lb_target_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb_target_group)); the read shows it (evidence section 2, block I3). Containers that have an address of their own are registered by IP address. The type is fixed when the group is made.

---

**Q12. Walk me through the health check of this project.**

The load balancer asks each target for `/` over HTTP every 30 seconds and waits up to 5 seconds. The code 200 counts as a success. Two successes in a row bring an unhealthy target back, three failures in a row take a healthy one out. Path, times and thresholds are written in `main.tf`; the code 200 is the default ([Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)). In deployment-01 both targets were `healthy` (evidence section 2, block I3).

**The State of a Target**

```mermaid
flowchart LR
    I[initial] -->|first check passes| H[healthy]
    H -->|3 failures in a row| U[unhealthy]
    U -->|2 successes in a row| H
    H -->|taken out of the group| D[draining]
```

---

**Q13. A server dies. How long do its clients notice?**

With these settings, until three checks have failed, 30 seconds apart: more than a minute in which it can still be given requests. That is the price of not reacting to one lost answer (`docs/design-decisions.md`, decision 7). Shorter times find it sooner and send more checks. It was not tested here: no instance was stopped in deployment-01, so this answer rests on the settings in `main.tf` and on the page ([Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)).

---

**Q14. All targets are unhealthy. What does the load balancer do?**

It sends requests to all of them anyway. AWS calls that failing open ([Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)). The thought behind it is that a check that fails everywhere is more likely wrong than every server at once. So "the site still answers" does not prove that the health check is well, and an alarm has to look at the number of healthy targets. That is different from an empty target group, which answers 503 ([Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)).

---

**Q15. The load balancer returns 502, 503 or 504. What does each tell you?**

Where to look ([Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)):

| Code | Meaning | First place to look |
|---|---|---|
| 502 | The target closed the connection or sent an answer that could not be read | The web server's log and its keep-alive time |
| 503 | No target is registered, or all are unused | The target group. In this project: is `enable_test_fixture` on? |
| 504 | No connection to the target in 10 seconds, or no answer before the idle timeout | Security groups first, then a slow application |

All three come from the load balancer. An error the application itself sends is passed through, and CloudWatch counts the two kinds apart ([Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)). The commands are in section 5 of `docs/troubleshooting.md`.

---

**Q16. How do you take a server out without dropping requests?**

Deregister it and let it drain. The load balancer stops sending it new requests and waits before it lets go; the wait is 300 seconds unless `deregistration_delay` says otherwise ([aws_lb_target_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb_target_group)). `main.tf` does not set it. For short web requests a lower value makes a deployment faster, for long downloads a higher one is right.

---

## Network Access

**Q17. Two security groups stand on the way of a request. What does each allow?**

The first lets the internet in to the load balancer, the second lets the load balancer in to the instances. The second names the first group as its source and no address range, so it holds whatever addresses the load balancer has at the moment. AWS recommends this chain ([Security groups for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-update-security-groups.html)). It is in `main.tf` and `fixture.tf`, and both read back so (evidence section 2, block I4).

**Who May Talk to Whom**

```mermaid
flowchart LR
    W[Internet] -->|TCP 80| S1[Group of the load balancer]
    S1 -->|TCP 80, to the VPC| S2[Group of the instances]
    W -.->|no rule, no public address| S2
```

---

**Q18. Why is the outbound rule of the load balancer limited, and is it as tight as it could be?**

It is limited because a load balancer has to reach its targets and nothing else; the earlier code allowed everything. It is not as tight as it could be: AWS recommends the targets' security group as the destination ([Security groups for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-update-security-groups.html)), and the code names the range of the VPC. The reason is that the targets' group exists only with the test fixture on (`docs/design-decisions.md`, decision 3). With fixed targets I would name the group.

---

**Q19. The instances have no outbound rule at all. How can they answer?**

Security groups are stateful. They remember a connection that was let in, and the answer to it may leave whatever the outbound rules say ([Amazon EC2 security group connection tracking](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/security-group-connection-tracking.html)). So `egress = []` in `fixture.tf` stops an instance from opening connections of its own and not from answering. The test shows it: the group had no outbound rule (evidence section 2, block I4), and all 20 requests were answered (evidence section 3, block B2). The price is that such an instance cannot load packages, which is why its page needs only what the image brings.

---

**Q20. How did you prove that port 443 is closed, and why was a control needed?**

By trying it. One connection went to port 443 of each address and got no answer in 10 seconds; the same machine connected to port 80 of the same addresses (evidence section 3, block B3). Without the control, silence could also mean a wrong name or a blocked network at the tester. Two reads say why nothing answers: there is one listener, on port 80 (evidence section 2, block I2), and no rule for 443 (evidence section 2, block I4).

---

**Q21. Should the servers behind a load balancer be in public subnets?**

No, private ones, as long as they do not have to be reached directly. Here they are in default subnets, which are public, because the default VPC has no other kind (`docs/design-decisions.md`, decision 1). What keeps them closed is that they have no public address and a group that lets in the load balancer only (evidence section 2, blocks I4 and I6). In production the subnet would be the second layer.

---

## Terraform Patterns

**Q22. In which order does Terraform build this, and how does it know?**

From the references in `main.tf`. The security group comes before the load balancer that uses it; the listener needs the ARN of the load balancer and of the target group, so it comes last. The two registrations need the target group and the instances. HashiCorp recommends such references over `depends_on` where they are possible ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)). The destroy goes the other way round, which matters here: a target group cannot be deleted while a listener refers to it ([DeleteTargetGroup](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_DeleteTargetGroup.html)).

```mermaid
flowchart TD
    V[data.aws_vpc.default] --> G[aws_security_group.alb_sg]
    V --> T[aws_lb_target_group.main]
    S[data.aws_subnet.default] --> B[aws_lb.main]
    G --> B
    B --> L[aws_lb_listener.http]
    T --> L
```

---

**Q23. Why does the code sort the zone names and use `for_each` for the subnets?**

So that the same input always gives the same result. The first two names of a sorted list are the same in every plan. With `for_each` each subnet lookup is known by its zone name and not by a position, so a change of the list cannot turn one subnet into the other. The filter on `opt-in-status` keeps Local Zones out ([aws_availability_zones](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/availability_zones)). It is a few lines in `main.tf`, in place of two variables that a reader had to fill in (`docs/design-decisions.md`, decision 1).

---

**Q24. How is the test fixture switched on and off?**

By one variable of the type `bool` and the `count` of each resource in `fixture.tf`: 0 or 1 for the image lookup and the security group, 0 or the number of zones for the instances and their registrations. The default is off, and then the plan has 4 to add; with it on there are 9 (evidence section 1, block APPLY). It is in the same state on purpose: one destroy removes everything. Anything that must outlive a test would not be built like this (`docs/design-decisions.md`, decision 8).

---

**Q25. What happens if you change `project_name` after the apply?**

More than a new label. The names of the load balancer, the target group and the security groups follow it. A load balancer's name cannot be changed after it is made ([Create an Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html)), and a new name forces a new target group ([aws_lb_target_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb_target_group)) and a new security group ([aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group)). So Terraform replaces them, and the new load balancer has another DNS name. The plan says so with `must be replaced`, and that is the line to look for in a review (`docs/design-decisions.md`, decision 9).

---

**Q26. Two of the outputs hold the account number. Is that a problem?**

It is a matter of care and not of a secret. An ARN of a load balancer holds the account number, the outputs `alb_arn` and `target_group_arn` in `outputs.tf` say so in their description, and in the evidence file it is masked (evidence section 1, block OUTPUTS). They are there because the CLI and other configurations need them. In a pipeline I would not print them into a log that others read. The DNS name is public anyway.

---

**Q27. An apply is interrupted while the load balancer is being made. What do you have now?**

Perhaps a load balancer that no state lists. Terraform knows only what its state maps to the code ([Purpose of Terraform State](https://developer.hashicorp.com/terraform/language/state/purpose)), and AWS may have finished what Terraform no longer waited for. It costs money, and a `terraform destroy` does not see it. So after an interrupted apply I search the account by the names and by the `Project` tag and import or remove what is there; section 6 of `docs/troubleshooting.md` has the commands. Deployment-01 was not interrupted (evidence section 1, block APPLY).

---

## Security

**Q28. This load balancer answers plain HTTP to the whole internet. Defend that, then fix it.**

The defence is short: it served one line with a zone name for one test, there is no certificate because there is no domain, and `docs/design-decisions.md`, decision 2, says all this openly. For anything real it is wrong, because everything on the way can be read and changed. The fix is an HTTPS listener with a certificate and a security policy ([Create an HTTPS listener for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html)), port 443 in the security group, and the listener on port 80 kept only to redirect ([Action types for listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/rule-action-types.html)).

```hcl
default_action {
  type = "redirect"
  redirect {
    port        = "443"
    protocol    = "HTTPS"
    status_code = "HTTP_301"
  }
}
```

This is an example; `main.tf` has a `forward` action.

---

**Q29. With HTTPS at the load balancer, is the traffic encrypted all the way?**

Not by itself. The load balancer decrypts the request with its certificate and then sends it to the target ([Create an HTTPS listener for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html)). With a target group for HTTP, as in `main.tf`, that second part is plain text inside the VPC. If a rule or a contract asks for more, the target group speaks HTTPS as well and the servers get certificates. Which one is right is a decision to write down and not a detail.

---

**Q30. What does dropping invalid header fields protect against, and did you test it?**

A header whose name holds anything but letters, digits and hyphens is removed and not passed on. AWS brought in the setting as a protection against HTTP desync ([Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)). It is off by default and on in `main.tf` (`docs/design-decisions.md`, decision 6). Tested was that it is set (evidence section 2, block I6). No request with such a header was sent, so I would not say that its effect was proven.

---

**Q31. Who can reach the two instances, and what could they do if one were taken over?**

Only the load balancer, on port 80. If somebody got in through the page all the same, they would be the user `nobody`, on an instance with no role, no way to open a connection out, and a metadata service that asks for a token (`fixture.tf`; evidence section 2, blocks I4 and I6). That is a lot of care for a test page. The reason to do it is that test instances are the ones that get forgotten.

---

**Q32. What is missing before you would call this secure?**

Encryption (decision 2), a record of who sent what (decision 5), a filter for hostile requests such as AWS WAF, and limits for a flood of them. The checks here show the settings of one load balancer at one moment (evidence section 2, blocks I1 to I6). They are no claim about compliance. The decisions are in `docs/design-decisions.md`.

---

## Production Readiness

**Q33. What would you change before real users depend on this?**

In this order: HTTPS with a domain (decision 2); a VPC of its own with private subnets for the targets (decision 1); deletion protection on (decision 4); access logs (decision 5); a health check that asks the application and not only for a page (decision 7); remote state (decision 10). And targets that replace themselves: an Auto Scaling group registers its instances in the target group, where `fixture.tf` registers two by hand. The decisions are in `docs/design-decisions.md`.

---

**Q34. What does a load balancer cost, and what makes it more expensive?**

A price for each hour, a part of an hour counting as a whole one, plus capacity units, plus the public addresses ([Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)). A capacity unit has four measures, and only the highest counts:

| Measure | One unit covers |
|---|---|
| New connections | 25 per second |
| Active connections | 3,000 per minute |
| Processed data | 1 GB per hour for instances, containers and IP targets |
| Rule evaluations | 1,000 per second |

The table is from the pricing page ([Elastic Load Balancing pricing](https://aws.amazon.com/elasticloadbalancing/pricing/)). The rates this deployment was planned with are in `docs/setup-guide.md`, step 10. The point to make: an idle load balancer still costs its hourly price and its addresses, so one that serves several applications by rules is cheaper than one for each.

---

**Q35. How would you run this for dev, staging and production?**

One configuration, one state per environment, and one variable definition file for each. `aws_region` and `project_name` are variables in `variables.tf` already, and all names follow the second, so two copies do not collide in one account (`docs/design-decisions.md`, decision 9). The network would become a variable first: with the default VPC all environments would share one. Terraform workspaces also keep one state per copy, but HashiCorp says they are not appropriate where separate credentials and access controls are needed ([State: Workspaces](https://developer.hashicorp.com/terraform/language/state/workspaces)).

---

**Q36. Where does the state belong, and what is sensitive in this one?**

In a remote backend with locking and encryption once more than one person works on it. The S3 backend locks with `use_lockfile`, and HashiCorp recommends Bucket Versioning for its bucket ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)). Here it is a local file, because one person applies and destroys in one sitting (`docs/design-decisions.md`, decision 10). Local state is plain text ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)), and this one holds the account number and the private addresses of the instances. It is never committed.

---

**Q37. How would you turn this into a module, and what would its interface be?**

Move the four resources into a folder of their own and make what varies the inputs: the VPC, the subnets, the name, the certificate once there is one, and whether it is internal. The outputs stay as in `outputs.tf`, because a caller needs the ARN of the target group to register its own targets. The data sources stay with the caller, so that the module does not decide about the network, and `fixture.tf` stays out, because a test belongs to the one who tests. The `provider` block does not move either: a module meant to be shared must not hold one ([Providers Within Modules](https://developer.hashicorp.com/terraform/language/modules/develop/providers)).

```hcl
module "web_entry" {
  source       = "../modules/alb"
  project_name = "<name>"
  vpc_id       = "<vpc-id>"
  subnet_ids   = ["<subnet-id>", "<subnet-id>"]
}
```

This is an example; the repository has no such module folder. The outputs of today lack the ARN of the listener, so that would be the first one to add.

---

## DevOps and Platform Engineering

**Q38. How would you put a change to this load balancer into a pipeline?**

Plan and apply as two steps with a review between them. The pipeline runs `terraform init -lockfile=readonly`, `terraform fmt -check`, `terraform validate` and a `terraform plan` with `-out`. The review looks for three things first: an inbound rule that is new, a listener that changes, and the words `must be replaced` at the load balancer, because then its DNS name changes. The apply runs exactly that file, which Terraform takes as the approval ([terraform apply](https://developer.hashicorp.com/terraform/cli/commands/apply)). After it, checks B1 to B3 of `docs/setup-guide.md`, step 8, run as a gate. As for secrets: the code holds none, and the pipeline should hold none either. It takes on a role for the run and gets temporary credentials, in place of an access key stored beside the code.

**From Change to Proof**

```mermaid
flowchart TD
    P[Pull request] --> V[fmt, validate]
    V --> L[plan, saved as a file]
    L --> R{Review: rules, listener, replacement}
    R -->|rejected| P
    R -->|approved| A[apply of that file]
    A --> C[Checks B1, B2 and B3]
```

---

**Q39. What would you monitor, and which alarm wakes you up?**

Elastic Load Balancing sends its metrics to CloudWatch, in the namespace `AWS/ApplicationELB` ([CloudWatch metrics for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-cloudwatch-metrics.html)). I would alarm on the number of healthy targets, because with none left the load balancer fails open and may still answer (Q14), and on the share of 5XX codes, those of the load balancer and those of the targets apart. The response time of the targets belongs on a dashboard. `main.tf` declares no alarm: what this project has is a check at one moment (evidence section 2, block I3).

---

**Q40. How do you deploy a new version of the application without a gap?**

With a second target group. The new version comes up in it and passes its health checks while users are still on the old one; then the listener's action points to the new group, all at once or by weights, and back again if it goes wrong. A `forward` action can name several target groups with weights ([Action types for listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/rule-action-types.html)). This project has the first half: a listener and a target group that are resources of their own in `main.tf`, so the switch is a change of one line.

```mermaid
flowchart LR
    L[Listener] -->|90| O[Target group, old version]
    L -->|10| N[Target group, new version]
```
