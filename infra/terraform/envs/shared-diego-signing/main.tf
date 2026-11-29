locals {
  name = "${var.application}-${var.group_name}"

  common_tags = {
    Application = var.application
    Group       = var.group_name
    Environment = var.environment
  }
}

# ---- signing storage (fastlane match) -----------------------------------

resource "aws_s3_bucket" "signing" {
  bucket = "${local.name}-diego-signing"

  # Holds the match-encrypted certs/profiles; Apple caps active distribution
  # certs, so losing the bucket forces a fleet-wide re-issue.
  lifecycle {
    prevent_destroy = true
  }

  tags = merge(local.common_tags, {
    Name = "${local.name}-diego-signing"
  })
}

resource "aws_s3_bucket_versioning" "signing" {
  bucket = aws_s3_bucket.signing.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "signing" {
  bucket = aws_s3_bucket.signing.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "signing" {
  bucket = aws_s3_bucket.signing.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---- CI access -----------------------------------------------------------
# DEFERRED: Bitbucket OIDC (provider + web-identity role) — iam:CreateOpenID-
# ConnectProvider is denied to both learner SSO and learner-atlantis-role
# (verified 2026-07-08), so the diego pipeline uses the runner Mac's host SSO
# profile instead. Re-add the provider/role from this branch's history once a
# mentor creates the provider. The policy below is the intended CI permission
# set either way (attach to the future role).

module "diego_ci_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-diego-ci-1"
  policy_description = "Diego CI: match certs bucket rw + diego-ci secret read"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListSigningBucket"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.signing.arn
      },
      {
        Sid      = "RwSigningObjects"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.signing.arn}/*"
      },
      {
        Sid      = "ReadDiegoCiSecret"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = "${aws_secretsmanager_secret.diego_ci.arn}*"
      }
    ]
  })

  tags = local.common_tags
}

