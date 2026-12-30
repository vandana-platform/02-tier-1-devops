# Design Decisions: ALB Baseline

This document records the key design decisions made during the implementation of the ALB Baseline module, along with the rationale and trade-offs considered. A statement about this project names the code file, the decision or the evidence section it rests on. Statements about how a service or tool behaves link the official documentation they come from.

---

## 1. The Default VPC and Its First Two Zones, Read and Not Created

**Decision:** `main.tf` reads the default VPC with `aws_vpc.default`, takes the first two standard Availability Zones of the Region by name, and puts the load balancer in the default subnet of each.

**Rationale:**
- An Application Load Balancer needs subnets in at least two Availability Zones ([Create an Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html)). Two is the least that works. Each more zone brings one more node with an address of its own ([Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)), and a public address is paid for.
- The earlier code asked the reader for a VPC ID and a list of subnet IDs. Looked up, nothing is typed in, and a missing VPC stops the plan before anything is created.
- The filter on `opt-in-status` leaves Local Zones out: they need an opt-in, and a load balancer that spans zones wants the standard ones ([aws_availability_zones](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/data-sources/availability_zones)).
- In deployment-01 it was in the default subnets of `us-east-1a` and `us-east-1b` (evidence section 2, block I1).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No network code and no ID to type | The project depends on a VPC outside its state, and a destroy leaves it in place |
| The same code works in another Region | A default subnet missing in one of the two zones stops the plan |
| The zones are the same in every plan, because the list is sorted | A third zone means a change of the code |

**When to change:** For anything beyond a lab. Pass in the public subnets of a VPC made for the purpose, and keep the targets in private ones: the load balancer reaches them over private addresses ([How Elastic Load Balancing works](https://docs.aws.amazon.com/elasticloadbalancing/latest/userguide/how-elastic-load-balancing-works.html)).

---

## 2. HTTP on Port 80, Open to the Internet, and Nothing on Port 443

**Decision:** `main.tf` declares one listener, HTTP on port 80, and one inbound rule, port 80 from `0.0.0.0/0`. There is no HTTPS listener and no rule for port 443.

**Rationale:**
- Said openly: traffic between a client and this load balancer is not encrypted, and anybody can send requests to it while it exists. For a page that holds one zone name, for the length of one test, that was accepted.
- An HTTPS listener needs a certificate on the load balancer ([Create an HTTPS listener for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html)). A public certificate cannot be had for the load balancer's own name under `amazonaws.com`; it needs a domain of your own ([Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html)). This project has none.
- The earlier code opened port 443 in the security group while no listener used it. A rule without a listener is an open door to nothing, so it was removed.
- In deployment-01 port 80 connected, and port 443 of the same addresses gave no answer (evidence section 3, block B3).

**Comparison: ways to take requests from the internet:**

| Way | Encrypted to the load balancer | What it needs | Source |
|---|---|---|---|
| HTTP on port 80, as here | No | Nothing more | `main.tf` |
| HTTPS on port 443 | Yes, and decrypted at the load balancer | A certificate and a security policy | [Create an HTTPS listener for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html) |
| Both, with port 80 only redirecting | Yes, after the redirect | The same, and a `redirect` action on the first listener | [Action types for listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/rule-action-types.html) |
| Port 80 from known addresses only | No | A list of address ranges in the inbound rule | [aws_security_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/security_group) |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The baseline works without a domain or a certificate | Everything on the way can be read and changed. No password, cookie or personal data may go through it |
| One port in, one listener, one thing to prove | A browser that insists on HTTPS gets no answer |

**Production mitigations:**
1. An HTTPS listener with a certificate from AWS Certificate Manager for your own domain, and a security policy chosen on purpose ([Create an HTTPS listener for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-https-listener.html)).
2. The listener on port 80 kept only to redirect to HTTPS ([Action types for listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/rule-action-types.html)).
3. A web access control list in front, if the application takes input from strangers.

---

## 3. The Way Out Ends at the VPC

**Decision:** The only outbound rule of the load balancer's security group in `main.tf` is TCP port 80 to the range of the default VPC. The earlier rule allowed everything to everywhere.

**Rationale:**
- A load balancer opens connections to its targets, for requests and for health checks, and here both use port 80. It needs no other way out.
- AWS recommends the security group of the targets as the destination ([Security groups for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-update-security-groups.html)). In this project that group exists only with the test fixture on, so a rule that names it would come and go with the fixture. The range of the VPC is always there.
- In deployment-01 the group read back with this one rule (evidence section 2, block I4), and requests passed (evidence section 3, block B2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing outside the VPC can be reached through the load balancer's rules | Wider than AWS recommends: any host in the VPC on port 80, not only the targets |
| The rule does not depend on the fixture | A target on another port needs a change here as well |

**When to change:** As soon as the targets are a fixed part of the project. Then name their security group in place of the range, once for the traffic port and once for the health check port if the two differ.

---

## 4. Deletion Protection Is Off

**Decision:** `main.tf` sets `enable_deletion_protection` to `false`, and says so in a comment.

**Rationale:**
- With the protection on, the load balancer cannot be deleted until it is turned off ([Edit attributes for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/edit-load-balancer-attributes.html)), and Terraform cannot delete it either ([aws_lb](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb)). This project is made and destroyed in one sitting.
- `false` is the default ([Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)). It is written out, so that a reader sees a choice and not an omission.
- In deployment-01 it read back as `false` (evidence section 2, block I6), and one `terraform destroy` removed everything (evidence section 4, block DESTROY).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The destroy needs one command | One wrong command, or one wrong click, removes the entry point of whatever stands behind it |
| Nothing stays behind and costs money | The DNS name goes with it. A new load balancer gets another one, and everything that points at the old name breaks |

**When to change:** For any load balancer that users depend on. Set it to `true`; a planned removal then takes two steps, and that is the point.

---

## 5. No Access Logs

**Decision:** `main.tf` declares no `access_logs` block, so the load balancer writes no record of its requests.

**Rationale:**
- Access logs are optional and off by default. They go to an Amazon S3 bucket you name, and the storage is charged ([Access logs for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-access-logs.html)). The bucket needs a policy that lets Elastic Load Balancing write to it ([Enable access logs for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/enable-access-logging.html)).
- That is a second set of resources with a lifetime of its own, for a load balancer that lives for one test.
- The checks need no log: each request and its answer is in the evidence file (evidence section 3, blocks B1 and B2).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| No bucket, no policy, nothing to empty at the destroy | Nobody can say who sent a request while the port was open |
| No client addresses are collected | After a failure there is nothing to read but the metrics |

**When to change:** Before real traffic. AWS now calls the delivery to S3 described above legacy and points to CloudWatch Logs as the more flexible way, set up on the tab **Integrations** of the load balancer ([Access logs for your Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-access-logs.html)).

---

## 6. Invalid Header Fields Are Dropped

**Decision:** `main.tf` sets `drop_invalid_header_fields` to `true`. The earlier code left it at its default.

**Rationale:**
- The default is `false`, and then a header with a name outside letters, digits and hyphens is passed on to the target ([Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)).
- AWS introduced the setting as a protection against HTTP desync, where a request is read in two ways on its path. A newer setting for the same purpose, the desync mitigation mode, is `defensive` by default, and AWS says that both are not needed at once ([Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/application-load-balancers.html)). This one is a line that costs nothing and can be read in the code.
- In deployment-01 it read back as `true` (evidence section 2, block I6). No check sent such a header, so the setting is proven and its effect is not.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Odd headers do not reach the application | An application that uses a header with an underscore in its name does not get it, and no error says so |
| Written in the code, so a plan shows when somebody turns it off | One setting more to know about when a header goes missing |

**When to change:** When an application behind it needs such a header and cannot be changed. Then rely on the desync mitigation mode alone, and say so in the code.

---

## 7. One Target Group by Instance ID, With Its Own Health Check

**Decision:** `main.tf` declares one target group for HTTP on port 80. It sets the health check itself and leaves the target type, the success code and the routing algorithm to their defaults.

**Rationale:**
- The target type defaults to `instance` ([aws_lb_target_group](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/lb_target_group)), which fits servers in the same VPC. It cannot be changed later without a new target group.
- The health check asks for `/` every 30 seconds and gives up after 5. Two successes bring a target back, and three failures take it out. The unhealthy threshold is one more than the default of the service ([Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)), so that a single lost answer does not remove one of two targets.
- The success code is 200 by default ([Health checks for Application Load Balancer target groups](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/target-group-health-checks.html)), and the page of the fixture is served with 200.
- In deployment-01 the settings read back as written and both targets were healthy (evidence section 2, block I3).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The timing of a failure can be read from the code: three failed checks, 30 seconds apart | A dead target can get requests for more than a minute before it is taken out |
| `/` works for any web server | It proves that a page is served and not that the application behind it is well |

**When to change:** When a real application stands behind it. Give it a path of its own that checks what the application needs, and choose the target type `ip` for containers that have an address of their own.

---

## 8. A Test Fixture, Off by Default

**Decision:** `fixture.tf` declares two small instances, one in each zone, with a security group and their registrations. They exist only when `enable_test_fixture` is true, and the default in `variables.tf` is false.

**Rationale:**
- A load balancer without a target answers every request with an error of its own. That shows a listener and nothing more. Something has to answer, and from both zones.
- Each instance answers with the name of its zone, so an answer says which one gave it. In deployment-01 all 20 requests were answered, by instances of both zones (evidence section 3, block B2).
- They are closed: no public address, no key pair, no outbound rule, and port 80 open to the load balancer's security group only (evidence section 2, blocks I4 and I6). `main.tf` works without them: the plan with the default has only the four resources of the project.
- They need nothing from outside. The page is written by the startup script and served by the Python that comes with Amazon Linux 2023, so nothing is downloaded and no way out is needed.

**Comparison: what can stand behind the listener in a test:**

| Way | What a request proves | Cost | Source |
|---|---|---|---|
| Nothing | That the listener is there: the load balancer answers 503 when no target is registered | None more | [Troubleshoot your Application Load Balancers](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/load-balancer-troubleshooting.html) |
| A `fixed-response` action | That the listener acts on its rule. The target group and the health check are not touched | None more | [Action types for listener rules](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/rule-action-types.html) |
| Two instances, as here | The whole way: listener, target group, health check, security groups, two zones | Two instances and their disks while they exist | `fixture.tf` |

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Behavior is proven, and the proof is part of the repository | Two instances, two root volumes and more code than the baseline itself |
| A reader who wants only the load balancer gets only that | With the default the load balancer has no target, and a request gets 503 |

**When to change:** When the project gets an application. Then its instances are the targets, and the fixture goes away.

---

## 9. Names, Tags and Outputs From One Variable

**Decision:** `variables.tf` declares `project_name`. `main.tf` and `fixture.tf` build every name from it, `provider.tf` sets the tags `Project`, `Tier` and `ManagedBy` once in `default_tags`, and `outputs.tf` returns two ARNs, the DNS name and the security group ID.

**Rationale:**
- A tag that must be on everything is declared in one place, so a new resource cannot miss it. The listener is one of those that are easily forgotten; here it has a `Name` as well.
- In deployment-01 every taggable resource carried the default tags (evidence section 2, block I5), and the cleanup searched the Region by the `Project` tag (evidence section 4, block CLEANUP).
- The DNS name is the one value a person needs, and it is public by nature. The two ARNs hold the account number, and their descriptions in `outputs.tf` say so. In the evidence file the number is masked (evidence section 1, block OUTPUTS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Names and tags cannot differ | The name of a load balancer may have 32 characters at most ([Create an Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html)), so `project_name` cannot grow far |
| A leftover is found by its tag | A new `project_name` gives new names. The name of a load balancer cannot be changed after it is made ([Create an Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/create-application-load-balancer.html)), so it is replaced, with a new DNS name |

**When to change:** When a second copy runs in the same account and Region. Give it another `project_name`: names of load balancers must be unique there ([CreateLoadBalancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/APIReference/API_CreateLoadBalancer.html)).

---

## 10. Local State, No Backend

**Decision:** The `terraform` block in `versions.tf` declares no backend, and no other file does. State is the file `terraform.tfstate` in this folder and is never committed.

**Rationale:**
- One person applies and destroys this project in one sitting.
- A remote backend needs resources of its own, which would have to exist before this project and outlive it.

**Trade-offs:**

| Benefit | Cost |
|---|---|
| Nothing to set up before `terraform init` | No shared copy. The local backend locks the state with system APIs on the local file system ([Backend Type: local](https://developer.hashicorp.com/terraform/language/backend/local)) |
| No extra resources to clean up | Local state is a plaintext file and is to be treated as sensitive ([Manage sensitive data](https://developer.hashicorp.com/terraform/language/manage-sensitive-data)). This one holds the account number inside the ARNs |

**Production mitigations:**
1. A remote backend with locking and encryption at rest. The S3 backend locks with `use_lockfile`, and HashiCorp points to Bucket Versioning for its bucket ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)).
2. State access limited to the people and pipelines that run Terraform.

---

## 11. Version Constraints and a Committed Lock File

**Decision:** `versions.tf` requires Terraform `>= 1.5.0` and the AWS provider `~> 5.0`. The lock file `.terraform.lock.hcl` is committed and holds the exact provider version, 5.100.0.

**Rationale:**
- The dependency lock file records the versions Terraform selected, so that it makes the same decisions again, and HashiCorp says to include it in version control ([Dependency Lock File](https://developer.hashicorp.com/terraform/language/files/dependency-lock)).
- `~>` lets only the last named part of a version increase ([Version constraints](https://developer.hashicorp.com/terraform/language/expressions/version-constraints)), so `~> 5.0` stays within major version 5, and an upgrade beyond it is a decision and not an accident.
- Deployment-01 ran with Terraform 1.14.6 and provider 5.100.0 (evidence section 1, block VERSIONS).

**Trade-offs:**

| Benefit | Cost |
|---|---|
| The same provider on every machine | Moving to a newer provider is a deliberate step: `terraform init -upgrade`, then a review of the plan |
| A clear floor for the Terraform version | The AWS provider is held to major version 5 |

**When to change:** When a feature of a newer provider major version is needed. Upgrade in a change of its own.
