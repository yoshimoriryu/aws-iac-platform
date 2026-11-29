mock_provider "aws" {}

variables {
  policy_name = "test-policy"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "arn:aws:s3:::test-bucket/*"
    }]
  })
}

run "policy_name_passed_through" {
  command = plan

  assert {
    condition     = aws_iam_policy.this.name == "test-policy"
    error_message = "IAM policy name must equal var.policy_name"
  }
}

run "policy_document_passed_through" {
  command = plan

  assert {
    condition     = aws_iam_policy.this.policy == var.policy_document
    error_message = "policy attr must equal var.policy_document verbatim"
  }
}

run "policy_document_is_valid_json" {
  command = plan

  assert {
    condition     = can(jsondecode(aws_iam_policy.this.policy))
    error_message = "policy attr must be valid JSON"
  }

  assert {
    condition     = jsondecode(aws_iam_policy.this.policy).Version == "2012-10-17"
    error_message = "policy document must use Version 2012-10-17"
  }
}

run "description_defaults_empty" {
  command = plan

  assert {
    condition     = aws_iam_policy.this.description == ""
    error_message = "Description must default to empty string"
  }
}
