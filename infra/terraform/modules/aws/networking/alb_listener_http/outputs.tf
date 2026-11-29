output "listener_arn" {
  description = "ARN of the HTTP listener"
  value       = aws_lb_listener.this.arn
}

output "listener_id" {
  description = "ID of the HTTP listener"
  value       = aws_lb_listener.this.id
}