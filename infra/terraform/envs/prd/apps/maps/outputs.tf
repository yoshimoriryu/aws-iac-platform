output "maps_security_group_id" {
  description = "ID of the maps security group"
  value       = module.maps_security_group.security_group_id
}

output "maps_alb_dns_name" {
  description = "DNS name of the maps ALB"
  value       = module.maps_alb.alb_dns_name
}

output "maps_alb_arn" {
  description = "ARN of the maps ALB"
  value       = module.maps_alb.alb_arn
}

output "maps_target_group_arn" {
  description = "ARN of the maps target group"
  value       = module.maps_target_group.target_group_arn
}

output "maps_asg_name" {
  description = "Name of the maps ASG"
  value       = module.maps_asg.asg_name
}

output "maps_asg_arn" {
  description = "ARN of the maps ASG"
  value       = module.maps_asg.asg_arn
}

output "maps_launch_template_id" {
  description = "ID of the maps launch template"
  value       = module.maps_launch_template.launch_template_id
}

output "maps_role_arn" {
  description = "ARN of the maps IAM role"
  value       = module.maps_role.role_arn
}

output "maps_role_name" {
  description = "Name of the maps IAM role"
  value       = module.maps_role.role_name
}