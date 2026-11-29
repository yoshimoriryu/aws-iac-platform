output "bucket_names" {
  description = "Names of the Terraform state S3 buckets"
  value       = [for b in aws_s3_bucket.terraform_state : b.bucket]
}

output "bucket_arns" {
  description = "ARNs of the Terraform state S3 buckets, keyed by bucket name"
  value       = { for k, b in aws_s3_bucket.terraform_state : k => b.arn }
}

output "bucket_region" {
  description = "Region of the Terraform state S3 buckets"
  value       = var.region
}
