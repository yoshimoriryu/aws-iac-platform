output "alb_arn" {
  description = "ARN of the shared internal dora ALB"
  value       = module.alb.alb_arn
}

output "https_listener_arn" {
  description = "ARN of the HTTPS listener (dev/stg attach host rules here)"
  value       = aws_lb_listener.https.arn
}

output "alb_dns_name" {
  description = "DNS name of the shared dora ALB"
  value       = module.alb.alb_dns_name
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the shared dora ALB"
  value       = module.alb.alb_zone_id
}

output "alb_security_group_id" {
  description = "Security group ID of the shared dora ALB"
  value       = module.alb_sg.security_group_id
}

output "http_listener_arn" {
  description = "ARN of the HTTP listener (default = redirect to HTTPS; dev/stg attach host FORWARD rules here so in-VPC service-to-service calls work over plain HTTP like prd)"
  value       = module.http_redirect.listener_arn
}
