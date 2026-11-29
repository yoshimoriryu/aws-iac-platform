output "listener_arn" {
  description = "ARN of the HTTPS listener"
  value       = aws_lb_listener.this.arn
}

output "listener_id" {
  description = "ID of the HTTPS listener"
  value       = aws_lb_listener.this.id
}