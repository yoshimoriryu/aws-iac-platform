output "vpc_id" {
  description = "ID of the VPC"
  value       = local.vpc_id
}

output "subnet_1_id" {
  description = "ID of private subnet 1"
  value       = module.subnet_1.subnet_id
}

output "subnet_2_id" {
  description = "ID of private subnet 2"
  value       = module.subnet_2.subnet_id
}

output "nat_gateway_id" {
  description = "ID of the shared NAT gateway"
  value       = local.nat_id
}

output "sqs_email_queue_url" {
  description = "URL of the shared email SQS queue"
  value       = module.sqs_email_queue.queue_url
}

output "sqs_email_queue_arn" {
  description = "ARN of the shared email SQS queue"
  value       = module.sqs_email_queue.queue_arn
}

output "sqs_email_dlq_url" {
  description = "URL of the shared email DLQ"
  value       = module.sqs_email_queue.dlq_url
}

output "ssm_core_policy_arn" {
  description = "ARN of the shared SSM core policy"
  value       = module.ssm_core_policy.policy_arn
}

output "artifacts_read_policy_arn" {
  description = "ARN of the shared artifacts read policy"
  value       = module.artifacts_read_policy.policy_arn
}

output "rds_master_secret_arn" {
  description = "ARN of the TF-owned RDS master credentials secret"
  value       = module.rds_master_secret.secret_arn
}