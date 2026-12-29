# main.tf
# Defines the S3 bucket baseline: one bucket, its versioning and its public access block

resource "aws_s3_bucket" "platform_baseline_bucket" {
  bucket = var.bucket_name

  tags = {
    Name = var.bucket_name
  }
}

resource "aws_s3_bucket_versioning" "platform_baseline_bucket" {
  bucket = aws_s3_bucket.platform_baseline_bucket.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "platform_baseline_bucket" {
  bucket                  = aws_s3_bucket.platform_baseline_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
