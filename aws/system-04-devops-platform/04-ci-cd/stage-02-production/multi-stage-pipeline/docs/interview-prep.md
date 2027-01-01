# Interview Questions: Multi-Stage Pipeline

DevOps-level interview questions on AWS CodePipeline and AWS CodeBuild, on starting a pipeline by an event and on artifacts that name their source, built on this project's Terraform code and on what its deployment showed. Questions are grouped by topic and progress from foundational to advanced.

An answer about this project names what it rests on: a code file, a decision in `docs/design-decisions.md`, or a section of the evidence file `docs/evidence/multi-stage-pipeline-deployment-01.txt`. A statement about how AWS or Terraform behaves links the official page it comes from.

---

## Foundational Pipeline Concepts

**Q1. What is AWS CodePipeline, and what does this project build with it?**

A service that takes a change through fixed stages until it is released or stopped. Each stage holds actions, and all of them must succeed before the run goes on ([How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html)). This project has three stages: Source takes a zip file from a bucket, Build makes an artifact out of it, and Test checks that artifact (`main.tf`). CodePipeline does none of the work itself. It moves things along and asks others to do it.

---

**Q2. What is the difference between CodePipeline and CodeBuild?**

CodeBuild runs commands in a container that exists for one build. CodePipeline decides what runs when, and hands the result of one step to the next. You can use CodeBuild alone, for example for a nightly job. In this project two CodeBuild projects do the work of two stages, and the pipeline calls them (`main.tf`).

| Question | CodePipeline | CodeBuild |
|---|---|---|
| What does it know? | Stages, order, artifacts | Commands, an image, a machine |
| What do you pay for? | The pipeline, with type V1 | Minutes |
| Where do I look when it fails? | Which stage? | Which phase, which command? |

The prices are in `docs/setup-guide.md`, step 11.

---

**Q3. What is an artifact, and where does it live between two stages?**

What a stage hands on: files, packed into one object. CodeBuild does not pass anything to the next build directly. Everything goes through the artifact store, which is a bucket (`main.tf`). In deployment-01 Build left an object of 653 bytes with three files in it, and Test read that object (evidence section 3, block B3). Two builds share nothing but that.

**The Way of One Source**

```mermaid
flowchart LR
    U[Upload of source.zip] --> S[Source]
    S -->|source_output| B[Build]
    B -->|build_output| T[Test]
    T -->|all checks hold| G[Run succeeded]
    T -->|a check fails| R[Run failed]
```

---

**Q4. What happens to a run when a stage fails?**

It stops there. The change goes no further, and the stage is free for the next run. One can retry the failed stage as long as no newer run has taken its place ([How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html)). In deployment-01 the third run passed Source and Build and failed in Test (evidence section 3, block B5). Had there been a deploy stage after Test, it would not have started.

---

**Q5. Two changes arrive within a minute. What does the pipeline do?**

A stage works on one run at a time. In the default mode a run that waits for a stage can be overtaken by a newer one, and then it does not go on ([How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html)). For a product where only the newest state counts, that is right. Where each change has to be checked by itself, it is wrong, and a pipeline of the type V2 can queue the runs (`docs/design-decisions.md`, decision 7).

---

**Q6. What does this project cost?**

Almost nothing, and it is good to know why. Nothing in it runs by the hour. A run costs two build minutes, because AWS rounds each build up to the next minute ([AWS CodeBuild pricing](https://aws.amazon.com/codebuild/pricing/)), and these builds need seconds. The pipeline itself has a price for each month in which a change runs through it, with the first 30 days free. The rates of the deployment and their source are in `docs/setup-guide.md`, step 11. What makes real pipelines expensive is time: long builds, large machines and runs that nobody needed.

---

## The Source and the Event

**Q7. How does a pipeline notice that there is something new?**

By asking again and again, by an event, or because somebody starts it. AWS recommends the event ([Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html)). Here the bucket tells Amazon EventBridge about each new object, a rule picks out the one that matters, and its target is the pipeline (`main.tf`; evidence section 2, block I5).

```mermaid
flowchart LR
    O[Object Created] --> E[Amazon EventBridge]
    E --> R{This bucket and this key?}
    R -->|yes| P[Start the pipeline]
    R -->|no| N[Nothing happens]
```

---

**Q8. Why is `PollForSourceChanges` written down as `false`?**

Because leaving it out means `true`. Polling and the event would then both start a run for the same change ([Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html)). It is a default that hurts only after you have built something better. In deployment-01 three uploads gave three runs (evidence section 3, blocks B2, B4 and B5), which is how I know that it works.

---

**Q9. Source and artifacts are in one bucket. Why does the pipeline not start itself for ever?**

Because the rule names the key and not only the bucket (`main.tf`). Each run writes two objects into the same bucket, and both raise an event. With a rule on the bucket alone, each run would start the next. AWS describes such loops and suggests an alarm on the costs as a second net ([Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)). The key comes from one variable that both the rule and the Source stage read (`docs/design-decisions.md`, decision 2).

---

**Q10. The first run of this pipeline failed. Is it broken?**

No. The history says where this run comes from: its trigger is `CreatePipeline`. AWS starts a run when a pipeline is created ([Start a pipeline in CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/pipelines-about-starting.html)), and without a source it could not succeed. It started no build (evidence section 3, block B1). One thing surprised me: the error was `PermissionError`, where I had expected a message about a missing object. The likely reason is that the new policy was not in effect yet. I can show that the same role worked later, but not why it failed then, and I say it that way (`docs/design-decisions.md`, decision 3).

---

**Q11. You uploaded a source and nothing happened. Where do you look?**

From the front to the back. Is the object there, under exactly the key of the rule? Does the bucket send events to EventBridge, and has that been on for more than five minutes ([Enabling Amazon EventBridge](https://docs.aws.amazon.com/AmazonS3/latest/userguide/enable-event-notifications-eventbridge.html))? Is the rule enabled? Did it match, and did the call of the target fail? EventBridge has the metrics `TriggeredRules` and `FailedInvocations` for the last two ([Troubleshooting Amazon EventBridge](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-troubleshooting.html)). If the target fails, I read the role of the rule. The commands are in `docs/troubleshooting.md`, section 3.

---

## Build and Test

**Q12. What is a buildspec, and where should it live?**

The list of commands for a build, by phases, with the files it hands on ([Build specification reference for CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/build-spec-ref.html)). Here both stand in `main.tf`, because the sample has no build of its own and everything can be read in one file. For real code I would keep it with the code, so that a change and the way to build it are reviewed together (`docs/design-decisions.md`, decision 4).

---

**Q13. What exactly does the Test stage of this project test?**

Three things about the artifact: its checksum still fits, its version has the form of three numbers, and the two files that name a version agree (`main.tf`). It tests no application, and I would not call it that. What it shows is the pattern: a stage that reads only what the stage before it made, and that can stop the run.

---

**Q14. How do you know that a test stage works?**

By giving it something that must fail. A green pipeline alone proves little; the earlier Test stage of this project could not fail at all (`docs/troubleshooting.md`, Issues Faced During Implementation). So the third source of deployment-01 has `version=one` as its first line. Build made an artifact out of it, and Test stopped it with `COMMAND_EXECUTION_ERROR` in the phase `BUILD` (evidence section 3, block B5). I would do the same for every gate somebody relies on.

---

**Q15. Why does Build not reject the wrong version itself?**

It could, and the run would end a few seconds sooner. Here the two have different jobs: Build makes, Test judges (`docs/design-decisions.md`, decision 4). That keeps the rule about versions in one place. Build still stops when it cannot work at all, for example when `app.txt` is missing. In real life I put cheap checks as early as possible and tell people which stage owns which rule.

---

**Q16. What does CodeBuild do when the second of five commands fails?**

It skips the other three, and the phase fails ([Build specification reference for CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/build-spec-ref.html)). That is why each check of Test is a command of its own (`main.tf`). A trap is a pipe: a shell reports the result of its last part, so a failure in front of it can be lost. In Test the last part of the pipe is `grep`, and its result is the one that counts.

---

**Q17. Which build image do you choose, and how do you keep it up to date?**

One of the images AWS provides, with its version in the name, here `amazonlinux-x86_64-standard:6.0` (`main.tf`). Then a build does not change under my hands. The price is that somebody has to raise the number, so I would put a date for it into the team's calendar or a job that compares it with the list of offered images. An image of my own pays off when installing tools takes longer than the build.

---

**Q18. The image says one Linux and the console speaks of another. How can that be?**

The image is what the build sees. Under it is a host that belongs to AWS, with a system of its own. In deployment-01 the image was version 6.0, and the console said that the host was Amazon Linux 2 and that AWS recommends Amazon Linux 2023 (`docs/setup-guide.md`, step 8). CodeBuild has a setting for the host, and it does not change the image ([ProjectEnvironment](https://docs.aws.amazon.com/codebuild/latest/APIReference/API_ProjectEnvironment.html)). The provider version in the lock file cannot set it ([aws_codebuild_project](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/codebuild_project)). It is written down as a known limit with a next step, and not worked around by hand (`docs/design-decisions.md`, decision 6).

---

## Artifacts and Versions

**Q19. Someone gives you an artifact. Which source was it made from?**

The artifact says so. Build writes the source version into `version.txt`, and with a source in Amazon S3 that is the version ID of the object. In deployment-01 the version ID of the upload, the revision of the run and the line in the artifact were the same (evidence section 3, blocks B2 and B3). With a Git source it would be the commit. Without such a line people guess from dates, and that goes well until the day it matters.

```mermaid
flowchart TD
    V[Version ID that Amazon S3 gives the upload] --> R[Revision of the run]
    R --> C[CODEBUILD_RESOLVED_SOURCE_VERSION in Build]
    C --> A[source_version in version.txt]
    A -.->|read backwards: which source?| V
```

---

**Q20. Why both a version ID and an application version?**

They answer different questions. The version ID is exact and made by a machine, and nobody can say it on the phone. The application version is a promise to people, and a person can get it wrong: two different sources can carry the same number. The artifact holds both, `app_version` and `source_version` (`main.tf`). If I may keep only one, I keep the exact one.

---

**Q21. What does S3 versioning do for a pipeline?**

It makes one key hold a history. Every upload under `source/source.zip` gets a version ID, and older ones stay readable by theirs ([Retaining multiple versions of objects with S3 Versioning](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Versioning.html)). CodePipeline requires it for a source in a bucket ([Amazon S3 source action reference](https://docs.aws.amazon.com/codepipeline/latest/userguide/action-reference-S3.html)). In deployment-01 the first source was read again after two newer ones had been uploaded, and it was the same file (evidence section 3, block B4).

---

**Q22. How do you go back to the version before the last one?**

In this project: upload the older source again, and the pipeline makes its artifact anew. Better is to keep the old artifact and deploy it as it is, because a second build is not guaranteed to give the same result. The artifacts are there for that; each run wrote its own, and none was replaced (evidence section 3, block B4). A pipeline of the type V2 can also roll back a stage ([What type of pipeline is right for me?](https://docs.aws.amazon.com/codepipeline/latest/userguide/pipeline-types-planning.html)).

---

**Q23. Does the lifecycle rule clean up old artifacts?**

No, and that is easy to miss. The rule removes noncurrent versions after 30 days. An artifact is written once under a name of its own, so it never becomes noncurrent, and it stays until the bucket is destroyed (evidence section 3, block B4; `docs/design-decisions.md`, decision 5). Only older sources are removed. For a long life I would add a rule for the folders of the pipeline.

---

## Terraform Patterns

**Q24. In which order does Terraform build this, and where did you have to help?**

Most of it follows from references in `main.tf`: the bucket and the log groups, then the roles and the builds, then the pipeline, then the rule's target. Help was needed in two places. The policy of the bucket waits for the public access block. And the pipeline names a role but not the policy of that role, and it starts to work at once, so the policies and the versioning are put before it. `depends_on` does both, which is what that argument is for ([depends_on reference](https://developer.hashicorp.com/terraform/language/meta-arguments/depends_on)).

```mermaid
flowchart TD
    B[aws_s3_bucket] --> V[versioning]
    B --> RP[role policies]
    L[log groups] --> CB[aws_codebuild_project]
    L --> RP
    CB --> P[aws_codepipeline]
    CB --> RP
    V -.->|depends_on| P
    RP -.->|depends_on| P
    P --> T[event target]
```

---

**Q25. Does `depends_on` guarantee that the permissions work when the pipeline starts?**

No. It guarantees that Terraform has made the policy before. IAM is eventually consistent, so a service may still get the old answer for a while ([Troubleshoot IAM](https://docs.aws.amazon.com/IAM/latest/UserGuide/troubleshoot.html)). That may be what happened to the first run of deployment-01, which ended with `PermissionError` (evidence section 3, block B1). It is likely and not proven. Some people add a pause. I would rather make sure that the first real use comes later and can be repeated, as the upload in this project does.

---

**Q26. Why is the bucket name partly random?**

Because a bucket name has to be unique across accounts ([General purpose bucket naming rules](https://docs.aws.amazon.com/AmazonS3/latest/userguide/bucketnamingrules.html)), and this code is public. With a fixed name only the first reader could deploy it. `random_id` in `main.tf` adds eight characters that stay the same as long as the state lives. Nobody has to type the name: it is an output, and the commands of the guide read it (`outputs.tf`).

---

**Q27. Why does Terraform not upload the source?**

Because a release is no infrastructure. With an `aws_s3_object` in the code, each new source would need a plan and an apply, and the state would fight with everybody who uploads in another way. The code makes the place and the trigger, and the upload belongs to whoever releases (`docs/design-decisions.md`, decision 3).

---

**Q28. What does `force_destroy` do here, and when is it a mistake?**

It empties the bucket when the bucket is destroyed, and what it deletes cannot be recovered ([aws_s3_bucket](https://registry.terraform.io/providers/hashicorp/aws/5.100.0/docs/resources/s3_bucket)). In a lab that is what I want: nothing was left after the destroy of deployment-01 (evidence section 4, block CLEANUP). In production it turns one wrong command into the loss of every release. Then it is `false`, and the error about a bucket that is not empty is a friend (`docs/design-decisions.md`, decision 10).

---

**Q29. After three runs, does a second plan show changes?**

No. It said "No changes" after three uploads and their runs (evidence section 2, block I8). Runs, builds, objects and logs are data, and Terraform does not manage them. If a plan did show a change, somebody would have touched the pipeline by hand, and I would read the difference before I apply over it. That is the reason to run such a plan regularly.

---

**Q30. Both CodeBuild projects look almost the same. Why no `for_each`?**

Because there are two, and they differ in the part that matters, the buildspec (`main.tf`). A loop would save some lines and hide which commands belong to which stage. With five projects that differ in a name and a size I would use one. Repetition that is easy to read is cheaper than a clever structure for two cases.

---

## Security

**Q31. Which roles are there, and what may each do?**

Three, one for each service that acts. EventBridge may start this one pipeline. CodePipeline may use the bucket and start the two builds. CodeBuild may use the bucket and write to two log groups (`docs/design-decisions.md`, decision 8). Each can be assumed by its one service only, and no statement has a wildcard action (evidence section 2, block I4).

```mermaid
flowchart LR
    E[EventBridge role] -->|start| P[Pipeline]
    P -->|runs as| PR[Pipeline role]
    PR -->|start, read| C[Two builds]
    PR -->|read, write| B[(Bucket)]
    C -->|run as| CR[CodeBuild role]
    CR -->|read, write| B
    CR -->|write| L[Two log groups]
```

---

**Q32. What is the weakest point of these permissions?**

The role of the builds. Both projects share it, and it may write anywhere in the bucket, also under the key of the source. So whoever controls a build could upload a new source and start the pipeline again. I name that openly, with the three steps that close it: limit the role to folders, give Test a role that only reads, and refuse writes under the key of the source to everybody but the uploader (`docs/design-decisions.md`, decision 8).

---

**Q33. Why is a pipeline an interesting target for an attacker?**

Because it holds permissions and runs whatever it is given. Where a source brings its own buildspec, whoever can change the source can run commands under the role of the build. Here the buildspecs stand in `main.tf`, which closes that way. Who can change an artifact can put something into a release. So I treat the upload like a deployment right, keep the roles small, and want to be able to say which source an artifact came from (evidence section 3, block B3). The checksum in this project protects against damage, not against an attacker, because whoever can change the file can change the checksum next to it.

---

**Q34. Is everything encrypted, and with which key?**

At rest, yes, with two kinds of key. The source has the default of the bucket, `AES256`. The artifacts have the AWS managed key `aws/s3`, although the code never says so (evidence section 2, block I3): CodePipeline uses it when no key is named ([Configure server-side encryption for artifacts stored in Amazon S3 for CodePipeline](https://docs.aws.amazon.com/codepipeline/latest/userguide/S3-artifact-encryption.html)). In transit the policy of the bucket refuses plain HTTP. I would take a key of my own when another account has to read the artifacts.

---

**Q35. How did you test that plain HTTP is refused?**

With the IAM policy simulator and the real policy: an explicit deny without HTTPS, allowed with it (evidence section 3, block B6). Not with a real request, and for a reason. A signed request over plain HTTP would show the ID of the access key to everybody on the way. So the evidence says "simulation". A test that creates the risk it looks for is a bad test.

---

## Production Readiness

**Q36. What is missing before this delivers real software?**

A place to deploy to. Then, in this order: the state in a remote backend, a message when a run fails, a deploy to a test environment, an approval, and production. The approval is an action type of CodePipeline that holds the run until somebody agrees ([How pipeline executions work](https://docs.aws.amazon.com/codepipeline/latest/userguide/concepts-how-it-works.html)). The list and what each step replaces is in `docs/design-decisions.md`, decision 11.

---

**Q37. How would you run this for dev, staging and production?**

One pipeline through all of them, and not one pipeline for each. The artifact is built once and then moves on unchanged, because a second build for production would be something nobody has tested. The environments live in accounts of their own, and the pipeline takes a role in each. The pipeline itself has one state, in a remote backend with locking ([Backend Type: s3](https://developer.hashicorp.com/terraform/language/backend/s3)). This project has none of that today (`docs/design-decisions.md`, decision 11).

---

**Q38. How would you turn this into a module, and what would its interface be?**

The bucket, the roles, the log groups, the pipeline and the event go in. Inputs: the name, the key of the source, the two buildspecs, the size of the builds and the retention. `force_destroy` becomes an input without a default, so that somebody has to decide. Outputs: the name of the bucket, the key and the name of the pipeline, as in `outputs.tf` today. The `provider` block stays out, because a module meant to be shared must not hold one ([Providers Within Modules](https://developer.hashicorp.com/terraform/language/modules/develop/providers)).

```hcl
module "orders_pipeline" {
  source             = "../modules/artifact-pipeline"
  name               = "<name>"
  source_object_key  = "source/source.zip"
  build_spec         = file("buildspec-build.yml")
  test_spec          = file("buildspec-test.yml")
  force_destroy      = false
  log_retention_days = 30
}
```

This is an example; the repository has no such module folder.

---

## DevOps and Platform Engineering

**Q39. What would you monitor on a pipeline?**

Whether it fails, how long it takes, and whether it runs at all. A failed run should reach the people who made the change, and not a mailbox. The length of a run is what makes people go around a pipeline, so I watch its trend. And a pipeline that has not run for a month is worth a look, because its next run will be the first with new images and new policies. Here each run with a source took 1.1 minutes (evidence section 3, blocks B2, B4 and B5). `main.tf` declares no alarm and no message (`docs/design-decisions.md`, decision 11).

---

**Q40. Fifty teams want a pipeline. What does the platform offer?**

A module with the safe parts built in, as in Q38: events in place of polling, small roles, logs that expire, artifacts that name their source. The teams bring their buildspecs and own their stages. Price and limits are worth a thought before that. Each V1 pipeline that is older than 30 days costs for every month in which a change runs through it (`docs/design-decisions.md`, decision 7). And the number of builds that may run at the same time is a quota for each account and Region ([Quotas for AWS CodeBuild](https://docs.aws.amazon.com/codebuild/latest/userguide/limits.html)), which fifty teams in one account would share. What does not scale is a team in the middle that writes everybody's pipeline by hand.
