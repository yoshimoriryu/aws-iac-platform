data "aws_iam_policy" "boundary" {
  arn = var.permission_boundary_arn
}

resource "aws_iam_role" "this" {
  name                 = var.role_name
  description          = var.role_description
  assume_role_policy   = var.assume_role_policy
  permissions_boundary = data.aws_iam_policy.boundary.arn

  tags = var.tags
}

resource "aws_iam_instance_profile" "this" {
  name = var.role_name
  role = aws_iam_role.this.name
}