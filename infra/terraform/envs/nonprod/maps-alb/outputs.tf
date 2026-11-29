output "alb_arn" {
  description = "ARN of the shared internal maps ALB"
  value       = module.alb.alb_arn
}

output "https_listener_arn" {
  description = "ARN of the HTTPS listener (dev/stg attach host rules here)"
  value       = aws_lb_listener.https.arn
}

output "alb_dns_name" {
  description = "DNS name of the shared maps ALB"
  value       = module.alb.alb_dns_name
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the shared maps ALB"
  value       = module.alb.alb_zone_id
}

output "alb_security_group_id" {
  description = "Security group ID of the shared maps ALB"
  value       = module.alb_sg.security_group_id
}
