# ---------------------------------------------------------
# S3 bucket (versioned) for the multi-stage pipeline
# Holds both the source zip and the pipeline artifacts
# ---------------------------------------------------------
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

resource "aws_s3_bucket" "artifacts" {
  bucket        = "${var.project_name}-${random_id.bucket_suffix.hex}"
  force_destroy = true

  tags = {
    Name = "${var.project_name}-artifacts"
  }
}

resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id

  rule {
    id     = "expire-old-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.artifact_retention_days
    }
  }
}

# Refuses every request that does not come over HTTPS
data "aws_iam_policy_document" "bucket_policy" {
  statement {
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.artifacts.arn,
      "${aws_s3_bucket.artifacts.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  policy = data.aws_iam_policy_document.bucket_policy.json

  depends_on = [aws_s3_bucket_public_access_block.artifacts]
}

# Sends the events of the bucket to EventBridge
resource "aws_s3_bucket_notification" "artifacts" {
  bucket      = aws_s3_bucket.artifacts.id
  eventbridge = true
}

# ---------------------------------------------------------
# Log groups of the two CodeBuild projects
# Declared here so that a destroy removes them
# ---------------------------------------------------------
resource "aws_cloudwatch_log_group" "build" {
  name              = "/aws/codebuild/${var.project_name}-build"
  retention_in_days = var.log_retention_days

  tags = {
    Name = "${var.project_name}-build-logs"
  }
}

resource "aws_cloudwatch_log_group" "test" {
  name              = "/aws/codebuild/${var.project_name}-test"
  retention_in_days = var.log_retention_days

  tags = {
    Name = "${var.project_name}-test-logs"
  }
}

# ---------------------------------------------------------
# IAM role for CodeBuild (build + test stages)
# ---------------------------------------------------------
data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "codebuild" {
  name               = "${var.project_name}-codebuild-role"
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json

  tags = {
    Name = "${var.project_name}-codebuild-role"
  }
}

data "aws_iam_policy_document" "codebuild_policy" {
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = [
      "${aws_cloudwatch_log_group.build.arn}:*",
      "${aws_cloudwatch_log_group.test.arn}:*",
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:PutObject",
      "s3:ListBucket",
    ]
    resources = [
      aws_s3_bucket.artifacts.arn,
      "${aws_s3_bucket.artifacts.arn}/*",
    ]
  }
}

resource "aws_iam_role_policy" "codebuild" {
  name   = "${var.project_name}-codebuild-policy"
  role   = aws_iam_role.codebuild.id
  policy = data.aws_iam_policy_document.codebuild_policy.json
}

# ---------------------------------------------------------
# CodeBuild projects: build + test stages
# ---------------------------------------------------------
resource "aws_codebuild_project" "build" {
  name         = "${var.project_name}-build"
  service_role = aws_iam_role.codebuild.arn

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/amazonlinux-x86_64-standard:6.0"
    type            = "LINUX_CONTAINER"
    privileged_mode = false
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.build.name
    }
  }

  # Makes the artifact out of the source: the file itself, its checksum, and its version
  source {
    type      = "CODEPIPELINE"
    buildspec = <<-EOT
      version: 0.2
      phases:
        build:
          commands:
            - test -s app.txt
            - test -n "$CODEBUILD_RESOLVED_SOURCE_VERSION"
            - mkdir -p dist
            - cp app.txt dist/app.txt
            - (cd dist && sha256sum app.txt > app.txt.sha256)
            - APP_VERSION="$(sed -n '1s/^version=//p' app.txt)"
            - printf 'app_version=%s\nsource_version=%s\n' "$APP_VERSION" "$CODEBUILD_RESOLVED_SOURCE_VERSION" > dist/version.txt
            - cat dist/version.txt
      artifacts:
        files:
          - dist/**/*
    EOT
  }

  tags = {
    Name = "${var.project_name}-build"
  }
}

resource "aws_codebuild_project" "test" {
  name         = "${var.project_name}-test"
  service_role = aws_iam_role.codebuild.arn

  artifacts {
    type = "CODEPIPELINE"
  }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/amazonlinux-x86_64-standard:6.0"
    type            = "LINUX_CONTAINER"
    privileged_mode = false
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.test.name
    }
  }

  # Checks the artifact: the checksum, the form of the version, and that both files name the same version
  source {
    type      = "CODEPIPELINE"
    buildspec = <<-EOT
      version: 0.2
      phases:
        build:
          commands:
            - (cd dist && sha256sum -c app.txt.sha256)
            - head -n 1 dist/app.txt | grep -Eq '^version=[0-9]+\.[0-9]+\.[0-9]+$'
            - grep -qxF "app_$(head -n 1 dist/app.txt)" dist/version.txt
            - grep -Eq '^source_version=.+$' dist/version.txt
            - echo "The artifact passed every check"
    EOT
  }

  tags = {
    Name = "${var.project_name}-test"
  }
}

# ---------------------------------------------------------
# IAM role for CodePipeline
# ---------------------------------------------------------
data "aws_iam_policy_document" "pipeline_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "pipeline" {
  name               = "${var.project_name}-pipeline-role"
  assume_role_policy = data.aws_iam_policy_document.pipeline_assume.json

  tags = {
    Name = "${var.project_name}-pipeline-role"
  }
}

data "aws_iam_policy_document" "pipeline_policy" {
  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:GetObjectTagging",
      "s3:GetObjectVersionTagging",
      "s3:PutObject",
      "s3:GetBucketAcl",
      "s3:GetBucketLocation",
      "s3:GetBucketVersioning",
      "s3:ListBucket",
    ]
    resources = [
      aws_s3_bucket.artifacts.arn,
      "${aws_s3_bucket.artifacts.arn}/*",
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "codebuild:BatchGetBuilds",
      "codebuild:StartBuild",
    ]
    resources = [
      aws_codebuild_project.build.arn,
      aws_codebuild_project.test.arn,
    ]
  }
}

resource "aws_iam_role_policy" "pipeline" {
  name   = "${var.project_name}-pipeline-policy"
  role   = aws_iam_role.pipeline.id
  policy = data.aws_iam_policy_document.pipeline_policy.json
}

# ---------------------------------------------------------
# CodePipeline: S3 Source -> Build -> Test (multi-stage)
# ---------------------------------------------------------
resource "aws_codepipeline" "main" {
  name          = "${var.project_name}-pipeline"
  role_arn      = aws_iam_role.pipeline.arn
  pipeline_type = "V1"

  artifact_store {
    location = aws_s3_bucket.artifacts.bucket
    type     = "S3"
  }

  stage {
    name = "Source"

    action {
      name             = "Source"
      category         = "Source"
      owner            = "AWS"
      provider         = "S3"
      version          = "1"
      output_artifacts = ["source_output"]

      # The EventBridge rule below starts the pipeline, so it does not poll
      configuration = {
        S3Bucket             = aws_s3_bucket.artifacts.bucket
        S3ObjectKey          = var.source_object_key
        PollForSourceChanges = "false"
      }
    }
  }

  stage {
    name = "Build"

    action {
      name             = "Build"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source_output"]
      output_artifacts = ["build_output"]

      configuration = {
        ProjectName = aws_codebuild_project.build.name
      }
    }
  }

  stage {
    name = "Test"

    action {
      name            = "Test"
      category        = "Test"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["build_output"]

      configuration = {
        ProjectName = aws_codebuild_project.test.name
      }
    }
  }

  tags = {
    Name = "${var.project_name}-pipeline"
  }

  # A new pipeline starts a run at once, so its permissions and the versioning come first
  depends_on = [
    aws_iam_role_policy.codebuild,
    aws_iam_role_policy.pipeline,
    aws_s3_bucket_versioning.artifacts,
  ]
}

# ---------------------------------------------------------
# EventBridge: an upload of the source object starts the pipeline
# The rule names the object key, because the pipeline writes its
# own artifacts into the same bucket
# ---------------------------------------------------------
data "aws_iam_policy_document" "events_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "events" {
  name               = "${var.project_name}-events-role"
  assume_role_policy = data.aws_iam_policy_document.events_assume.json

  tags = {
    Name = "${var.project_name}-events-role"
  }
}

data "aws_iam_policy_document" "events_policy" {
  statement {
    effect    = "Allow"
    actions   = ["codepipeline:StartPipelineExecution"]
    resources = [aws_codepipeline.main.arn]
  }
}

resource "aws_iam_role_policy" "events" {
  name   = "${var.project_name}-events-policy"
  role   = aws_iam_role.events.id
  policy = data.aws_iam_policy_document.events_policy.json
}

resource "aws_cloudwatch_event_rule" "source_uploaded" {
  name        = "${var.project_name}-source-uploaded"
  description = "Starts the pipeline when a new source object is uploaded"

  event_pattern = jsonencode({
    source      = ["aws.s3"]
    detail-type = ["Object Created"]
    detail = {
      bucket = { name = [aws_s3_bucket.artifacts.bucket] }
      object = { key = [var.source_object_key] }
    }
  })

  tags = {
    Name = "${var.project_name}-source-uploaded"
  }
}

resource "aws_cloudwatch_event_target" "pipeline" {
  rule      = aws_cloudwatch_event_rule.source_uploaded.name
  target_id = "pipeline"
  arn       = aws_codepipeline.main.arn
  role_arn  = aws_iam_role.events.arn
}
