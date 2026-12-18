# Claude Code: Repo Conventions

This file owns the format and section structure of a project's six documents: `README.md` and the five files in `docs/`. It holds one template per document: its sections in a fixed order and its format rules. What a document may claim, the evidence behind it and when a project is done are owned by the project standard, which the session's kickoff carries. Where this file and the standard's text in the kickoff conflict, the session follows the standard and reports the conflict.

---

## General Content Rule

Never target a fixed number for decisions, steps, questions, bullet points or any other content element beyond what a template below fixes. Depth follows the project's own size, measured from its code (resource types, variables, outputs) and its evidence. No padding to reach a number, and no thin document for a large project.

---

## Reference Project and Pattern

The reference project is `vpc-baseline`, the only project whose six documents meet the project standard:

aws/system-02-networking-platform/02-infrastructure/stage-01-foundation/vpc-baseline/

It shows tone, citation and the evidence markers. Its size comes from its own code (fourteen resources of seven kinds and a test fixture); a new project's documents take their size from the new project's code, not from the reference.

Before any document is written, read this file's template for it and the same document in every written project of the repository: lines, sections, entries, code blocks, diagrams and table rows. Show the comparison, then write. The other written projects show the shared structure. Where they differ from a template here (long dashes, output typed under "Example:", prerequisites as a list, a generic Terraform opening, no official links), the template wins.

---

## Rules for All Six Documents

- No long dash (an em dash or an en dash) anywhere, titles and headings included. A title uses a colon: `# Architecture: VPC Baseline`.
- Two kinds of statement. A statement about this project names what it rests on: a code file, a decision in `docs/design-decisions.md` by its number, or a section and block of the evidence file. A statement about how AWS or Terraform behaves links the official page it comes from.
- Output of the project is never typed by hand. It is placed by a script from the evidence file, inside evidence markers (below), with its citation.
- A section that depends on execution carries the marker `NOT YET VERIFIED` until evidence exists. A finished project has no marker left.
- No account number, unmasked ARN, public IP address, key, token or email address. An ARN in placed output keeps its form and carries `<AWS_ACCOUNT_ID>` in place of the account number. Public addresses in placed output appear as the placeholders of the evidence file (`<PUBLIC_IP_A>` and so on).
- Sections are separated by a line holding `---`.

### Evidence markers

Output from the evidence file sits between two marker lines and is followed by its source:

~~~
<!-- evidence: <evidence file name> section <N> block <BLOCK> -->
```text
<output, copied from the block>
```
*Source: `docs/evidence/<evidence file name>`, section <N>, block <BLOCK>.*
<!-- /evidence -->
~~~

The evidence file is `docs/evidence/<project folder name>-deployment-<two digit counter>.txt`, in four sections: 1 the deployment result and its outputs, 2 inspection of the main resources, 3 the behavior checks, 4 cleanup after destroy. A script places each region and a check fails on any difference between a region and its block.

### Project types

These templates are for Type 1, a Terraform deployment: every written project of the repository is Type 1. For Type 2 (deployed without Terraform) and Type 3 (no deployment), the kickoff names which sections change. No step is invented for a type that does not have it.

---

## Diagram Rules

- `interview-prep.md`: Mermaid diagrams only (flowchart LR, flowchart TD, graph TD, graph LR)
- `architecture.md`: ASCII art only (`└──`, `│`, `▼`, `├──` style trees and flow arrows)
- All other files: no diagrams of any kind

Mermaid diagrams in interview-prep.md sit inside the answer paragraph of the question they serve, not as sections of their own. Use them where a concept genuinely benefits from a picture: workflows, dependency graphs, architecture layers.

---

## README.md Template

An H1 title and a short purpose description, then 10 sections in this order:

1. `## Platform Context`: table of Repository Layer, Cloud Provider, Platform System, Capability Layer, Infrastructure Stage
2. `## Resources Created`: table of the resources the code creates, by resource type
3. `## Prerequisites`: table of Requirement, Version, Link, with versioned links
4. `## Project Structure`: ASCII code tree of the project folder
5. `## Input Variables`: table of every variable
6. `## Terraform Workflow`: bash blocks for init, plan, apply and destroy, with a destroy cost warning
7. `## Outputs`: table of every output, then the output of the deployment inside evidence markers (section 1, block OUTPUTS). Until that output exists, `NOT YET VERIFIED` stands in place of the block
8. `## Verification Results`: table of Check, Result and Evidence, one row per check of the evidence file, each row citing its section and block. `NOT YET VERIFIED` until evidence exists
9. `## Troubleshooting`: the main errors of this project, each pointing to its entry in `docs/troubleshooting.md`
10. `## Learning Outcomes`: bullet list

---

## architecture.md Template

An H1 title and a one-line overview, then 8 sections in this order:

- `## Overview`: what the project provisions, and the repository path as an ASCII tree
- `## Infrastructure Components`: ASCII tree with the actual values, resource names and attributes from the code
- `## Terraform File Responsibilities`: table covering every `.tf` file and its exact purpose
- `## Resource Architecture`: an ASCII dependency diagram, then one `###` subsection per resource type (resources of one type that differ only by tier are one subsection), and one for a test fixture if the code has one. Each subsection has an attributes table
- `## Data Flow`: ASCII diagram from the CLI through the provider to the resources and the outputs
- `## Tagging Strategy`: table
- `## State Management`: honest about local state now and what production needs
- `## Region`: with a bash override example

The document describes the code and names the code file of each statement. It links an official page only where it states how a service behaves.

---

## design-decisions.md Template

- H1 title and one opening paragraph. The paragraph says what the document records and states the two kinds of statement: a statement about this project names its code file, decision or evidence section; a statement about how a service or tool behaves links the official documentation it comes from
- Numbered decisions, `## N. <title>`, one for every separate choice in the code that is not obvious, including what the project deliberately leaves out
- Each decision follows exactly this format:
  - **Decision:** one clear sentence of what was chosen, naming the code file
  - **Rationale:** bullet points explaining why, enough to justify the choice
  - **Trade-offs:** table of Benefit | Cost
  - Where options were weighed: a comparison table with a Source column, each row citing the code or an official page
  - One closing field: **When to change**, **Recommended next step** or **Production mitigations**. Production mitigations are numbered in order of preference
- Honest about the risks and shortcuts taken at foundation stage

---

## setup-guide.md Template

- H1 title and a short intro: what the guide does and what the project demonstrates. The intro says that every output block is real output placed by a script from the evidence file, that resource IDs will differ in the reader's account, which placeholders stand for masked values, and which options the deployment's scripts added to the commands
- `## Prerequisites`: table of Requirement and Version or Notes. The Permissions row names the kinds of permission the project needs, by service and action group (create, describe, tag, delete of named resource kinds), not a policy document
- Numbered steps, in this order (10):
  1. Navigate to the Project
  2. Configure AWS Credentials
  3. Initialize Terraform (evidence section 1, block VERSIONS)
  4. Validate the Configuration
  5. Review the Execution Plan
  6. Apply the Infrastructure (evidence section 1, block APPLY)
  7. Verify the <resources> in AWS, named for what the project builds (evidence section 2, and section 1 block OUTPUTS)
  8. Prove the Behavior (evidence section 3 only)
  9. Review Terraform State
  10. Destroy the Infrastructure (evidence section 4, blocks DESTROY and CLEANUP)

  A step the project needs that is not on this list (for example uploading content) goes between Apply and Verify and takes the next number.
- Each step has: a one-line explanation of what it does, a bash block, and a tip or warning note where relevant. A step whose output is in the evidence file shows it inside evidence markers with its citation. A step whose output is not in the evidence file has no output block
- Step 7 (Verify) has three parts, in this order:
  - `### Via AWS CLI`: the inspection checks, each with its output placed from section 2
  - `### Via AWS Console`: right after the CLI checks of the same resources, for each resource the project creates: the console page to open, what to select or filter, which tab to open, and the exact value to see. For a network project that is at least: the VPC (CIDR, DNS hostnames, DNS resolution), each subnet (CIDR, zone, auto-assign public IP), the internet gateway (state, attached VPC), the NAT gateway (state, subnet, Elastic IP), each route table (routes and their targets, subnet associations) and the tags. Written during the deployment while the resources exist, and confirmed by the repository owner on screen; never written from memory. A reader's guide: the evidence stays the CLI checks
  - `### Via Terraform Output`: the outputs, placed from section 1 block OUTPUTS
- Step 8 (Prove the Behavior): each behavior check of the kickoff, what it proves, its command, and its output placed from section 3
- Step 10 (Destroy) has a cost note. A cost figure is written only with its source, such as the provider's pricing page or the AWS Price List service. Without a source, no figure is written
- `## Optional: <overrides>` at the end: variable overrides by `-var` flag and by a tfvars file

---

## troubleshooting.md Template

- H1 title, then one label paragraph that serves as the summary. It says that the numbered sections are known failure scenarios, how AWS and Terraform are documented to fail for what this project creates, each with the official page it comes from, and that none of them occurred in this build; and that the last section holds only what really happened while the project was built. No other opening line
- Numbered category sections, `## N. <category>`, by problem type, following the services and features the code uses
- Each known failure scenario follows exactly this format:
  - `### <error name or short title>`, with no long dash
  - **Source:** the official page or pages it comes from
  - **Symptom:** the exact error message in a code block; where the official pages give no fixed message, one sentence that says so, and no message is invented
  - **Cause:** plain English explanation
  - **Fix:** a bash, HCL or JSON code block with real commands, steps numbered when there are several
- Real AWS CLI commands with `--query` and `--output` flags throughout
- A known failure scenario is never written as if it occurred during this build
- This section always comes last:

  ## Issues Faced During Implementation
  *This section documents real issues encountered while building this
  module as a personal reference.*

  Before deployment it carries `NOT YET VERIFIED`. After deployment it lists only problems that really occurred during the build, each as `###` title, **Symptom:**, **Cause:**, **Fix:**, with no Source line. If the build had none, one sentence says so. Expected or typical problems do not belong here.

---

## interview-prep.md Template

- H1 title and a one-line description, then one paragraph stating the two kinds of statement: an answer about this project names what it rests on (a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file); a statement about how AWS or Terraform behaves links the official page
- Questions grouped in topic sections. Coverage progresses in this order:
  1. Foundational: what the service is, its core concepts
  2. Service Specific: a deep dive on the service this project builds, in one or more sections
  3. Terraform Patterns: how the resources are declared and managed
  4. Security: permissions, encryption, compliance
  5. Production Readiness: multiple environments, remote state, modules
  6. DevOps and Platform Engineering: CI/CD, monitoring, scaling, secrets
- No generic opening on Terraform itself: the first section is the service's foundations
- Format per question:
  - **Q[number]. Bold question**
  - A direct answer paragraph
  - A Mermaid diagram inside the answer where the concept benefits from it
  - A comparison table inside the answer where relevant
- Questions grow with the resource kinds of the project. Deep enough to prepare for a Tier 2 DevOps interview on the service: not a quick overview, not an exhaustive textbook

---

## Commit Message Prefixes

A commit message begins with one of five prefixes:

- `feat:` project code
- `fix:` corrections
- `docs:` documents
- `chore:` repository housekeeping
- `ci:` workflows
