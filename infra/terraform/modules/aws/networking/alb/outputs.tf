output "alb_arn" {
  description = "ARN of the ALB"
  value       = aws_lb.this.arn
}

output "alb_id" {
  description = "ID of the ALB"
  value       = aws_lb.this.id
}

output "alb_name" {
  description = "Name of the ALB"
  value       = aws_lb.this.name
}

output "alb_dns_name" {
  description = "DNS name of the ALB"
  value       = aws_lb.this.dns_name
}

output "alb_zone_id" {
  description = "Canonical hosted zone ID of the ALB (for Route53 alias records)"
  value       = aws_lb.this.zone_id
}