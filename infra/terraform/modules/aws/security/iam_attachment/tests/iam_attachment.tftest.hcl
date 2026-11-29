mock_provider "aws" {}

variables {
  role_name  = "test-role"
  policy_arn = "arn:aws:iam::123456789012:policy/test-policy"
}

run "role_and_policy_passed_through" {
  command = plan

  assert {
    condition     = aws_iam_role_policy_attachment.this.role == "test-role"
    error_message = "role attr must equal var.role_name"
  }

  assert {
    condition     = aws_iam_role_policy_attachment.this.policy_arn == "arn:aws:iam::123456789012:policy/test-policy"
    error_message = "policy_arn attr must equal var.policy_arn"
  }
}
