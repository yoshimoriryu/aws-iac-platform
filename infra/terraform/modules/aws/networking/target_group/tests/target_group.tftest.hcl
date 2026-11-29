mock_provider "aws" {}

variables {
  target_group_name = "test-tg"
  port              = 80
  vpc_id            = "vpc-0123456789abcdef0"
}

run "name_port_vpc_passed_through" {
  command = plan

  assert {
    condition     = aws_lb_target_group.this.name == "test-tg"
    error_message = "TG name must equal var.target_group_name"
  }

  assert {
    condition     = aws_lb_target_group.this.port == 80
    error_message = "TG port must equal var.port"
  }

  assert {
    condition     = aws_lb_target_group.this.vpc_id == "vpc-0123456789abcdef0"
    error_message = "TG vpc_id must equal var.vpc_id"
  }
}

run "protocol_defaults_http" {
  command = plan

  assert {
    condition     = aws_lb_target_group.this.protocol == "HTTP"
    error_message = "Protocol must default to HTTP"
  }
}

run "target_type_defaults_instance" {
  command = plan

  assert {
    condition     = aws_lb_target_group.this.target_type == "instance"
    error_message = "target_type must default to 'instance'"
  }
}

run "health_check_defaults_sensible" {
  command = plan

  assert {
    condition     = aws_lb_target_group.this.health_check[0].path == "/"
    error_message = "Default health_check_path must be '/'"
  }

  assert {
    condition     = aws_lb_target_group.this.health_check[0].matcher == "200"
    error_message = "Default health_check_matcher must be 200"
  }

  assert {
    condition     = aws_lb_target_group.this.health_check[0].interval == 30
    error_message = "Default health_check_interval must be 30s"
  }
}

run "no_targets_by_default" {
  command = plan

  assert {
    condition     = length(aws_lb_target_group_attachment.this) == 0
    error_message = "No targets must be attached when target_ids is empty (ASG attaches them)"
  }
}

run "explicit_targets_attached" {
  command = plan

  variables {
    target_ids = ["i-aaaaaaaa", "i-bbbbbbbb"]
  }

  assert {
    condition     = length(aws_lb_target_group_attachment.this) == 2
    error_message = "Each target_id must produce one attachment"
  }
}
