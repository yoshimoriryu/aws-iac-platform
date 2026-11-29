output "dora_security_group_id" {
  description = "ID of the dora security group"
  value       = module.dora_security_group.security_group_id
}

output "dora_alb_dns_name" {
  description = "DNS name of the dora ALB"
  value       = module.dora_alb.alb_dns_name
}

output "dora_alb_arn" {
  description = "ARN of the dora ALB"
  value       = module.dora_alb.alb_arn
}

output "dora_target_group_arn" {
  description = "ARN of the dora target group"
  value       = module.dora_target_group.target_group_arn
}

output "dora_asg_name" {
  description = "Name of the dora ASG"
  value       = module.dora_asg.asg_name
}

output "dora_asg_arn" {
  description = "ARN of the dora ASG"
  value       = module.dora_asg.asg_arn
}

output "dora_launch_template_id" {
  description = "ID of the dora launch template"
  value       = module.dora_launch_template.launch_template_id
}

output "dora_role_arn" {
  description = "ARN of the dora IAM role"
  value       = module.dora_role.role_arn
}

output "dora_role_name" {
  description = "Name of the dora IAM role"
  value       = module.dora_role.role_name
}

output "dora_secret_arn" {
  description = "ARN of the Dora secret"
  value       = module.dora_secret.secret_arn
}

output "dora_secret_name" {
  description = "Name of the Dora secret"
  value       = module.dora_secret.secret_name
}