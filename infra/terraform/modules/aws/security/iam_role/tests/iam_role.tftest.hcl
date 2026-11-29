mock_provider "aws" {
  mock_data "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/test-boundary"
    }
  }
}

variables {
  role_name               = "test-role"
  permission_boundary_arn = "arn:aws:iam::123456789012:policy/test-boundary"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

run "role_name_passed_through" {
  command = plan

  assert {
    condition     = aws_iam_role.this.name == "test-role"
    error_message = "IAM role name must equal var.role_name"
  }
}

run "permission_boundary_attached" {
  command = plan

  assert {
    condition     = aws_iam_role.this.permissions_boundary == "arn:aws:iam::123456789012:policy/test-boundary"
    error_message = "Permission boundary must be attached to the role (org policy requirement)"
  }
}

run "assume_role_policy_passed_through" {
  command = plan

  assert {
    condition     = aws_iam_role.this.assume_role_policy == var.assume_role_policy
    error_message = "Assume role policy must equal var.assume_role_policy"
  }
}

run "instance_profile_created_with_same_name" {
  command = plan

  assert {
    condition     = aws_iam_instance_profile.this.name == "test-role"
    error_message = "Instance profile name must equal role name (consistent lookup pattern)"
  }
}

run "instance_profile_references_role" {
  command = plan

  assert {
    condition     = aws_iam_instance_profile.this.role == aws_iam_role.this.name
    error_message = "Instance profile must reference the created role"
  }
}
