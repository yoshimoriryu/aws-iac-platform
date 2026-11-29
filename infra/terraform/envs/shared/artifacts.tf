# Unified app-artifacts bucket (gap G2). s3://procal-g1-artifacts already
# exists LIVE — app pipelines upload to it and runner_ci_policy (iam.tf)
# grants path-scoped PutObject on it — but until now nothing in Terraform
# created it. The import block below makes the first Atlantis plan ADOPT the
# live bucket into this stack's state instead of trying to (and failing to)
# create it. The plan MUST show "1 to import" and "0 to destroy"; the three
# "to add" resources are config PUTs on the same bucket (versioning / SSE /
# public-access-block), not new buckets.

import {
  to = aws_s3_bucket.artifacts
  id = var.artifacts_bucket_name
}

resource "aws_s3_bucket" "artifacts" {
  bucket = var.artifacts_bucket_name

  # Live CI artifacts + packer bake inputs live here; losing the bucket
  # breaks every app deploy. Renames/replacements must be a deliberate,
  # separate change.
  lifecycle {
    prevent_destroy = true
  }

  tags = merge(local.common_tags, {
    Name = var.artifacts_bucket_name
  })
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
