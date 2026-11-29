mock_provider "aws" {}

variables {
  alb_name           = "test-alb"
  security_group_ids = ["sg-0123456789abcdef0"]
  subnet_ids         = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef0"]
}

run "name_passed_through" {
  command = plan

  assert {
    condition     = aws_lb.this.name == "test-alb"
    error_message = "ALB name must equal var.alb_name"
  }
}

run "load_balancer_type_is_application" {
  command = plan

  assert {
    condition     = aws_lb.this.load_balancer_type == "application"
    error_message = "load_balancer_type must be 'application' (NLB/GWLB belongs in a different module)"
  }
}

run "internal_defaults_false" {
  command = plan

  assert {
    condition     = aws_lb.this.internal == false
    error_message = "internal must default to false (internet-facing by default for app ALB)"
  }
}

run "http2_enabled_by_default" {
  command = plan

  assert {
    condition     = aws_lb.this.enable_http2 == true
    error_message = "HTTP/2 must default to enabled"
  }
}

run "deletion_protection_defaults_false" {
  command = plan

  assert {
    condition     = aws_lb.this.enable_deletion_protection == false
    error_message = "deletion_protection must default to false; envs must opt in"
  }
}

run "subnets_passed_through" {
  command = plan

  assert {
    condition     = length(aws_lb.this.subnets) == 2
    error_message = "ALB must attach to all provided subnets"
  }
}
