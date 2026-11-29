output "signing_bucket_name" {
  description = "S3 bucket for the fastlane match encrypted certs/profiles"
  value       = aws_s3_bucket.signing.bucket
}

output "diego_ci_secret_arn" {
  description = "Secrets Manager ARN for the diego CI secrets (value seeded out-of-band)"
  value       = aws_secretsmanager_secret.diego_ci.arn
}
