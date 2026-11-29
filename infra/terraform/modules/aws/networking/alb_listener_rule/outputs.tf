output "rule_arn" {
  description = "ARN of the listener rule"
  value       = aws_lb_listener_rule.this.arn
}
