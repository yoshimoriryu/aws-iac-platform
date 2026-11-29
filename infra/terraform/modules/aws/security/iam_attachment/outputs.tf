output "role_name" {
  description = "Name of the IAM role"
  value       = aws_iam_role_policy_attachment.this.role
}

output "policy_arn" {
  description = "ARN of the attached policy"
  value       = aws_iam_role_policy_attachment.this.policy_arn
}