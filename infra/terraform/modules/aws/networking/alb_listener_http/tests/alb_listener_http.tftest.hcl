mock_provider "aws" {}

variables {
  alb_arn          = "arn:aws:elasticloadbalancing:ap-southeast-3:123456789012:loadbalancer/app/test-alb/1234567890abcdef"
  target_group_arn = "arn:aws:elasticloadbalancing:ap-southeast-3:123456789012:targetgroup/test-tg/1234567890abcdef"
}

run "listens_on_port_80_http" {
  command = plan

  assert {
    condition     = aws_lb_listener.this.port == 80
    error_message = "HTTP listener must use port 80"
  }

  assert {
    condition     = aws_lb_listener.this.protocol == "HTTP"
    error_message = "HTTP listener must use protocol HTTP"
  }
}

run "forward_action_targets_group" {
  command = plan

  variables {
    default_action_type = "forward"
  }

  assert {
    condition     = aws_lb_listener.this.default_action[0].type == "forward"
    error_message = "default_action must be 'forward' when default_action_type=forward"
  }

  assert {
    condition     = aws_lb_listener.this.default_action[0].target_group_arn == var.target_group_arn
    error_message = "Forward action must point at the supplied target_group_arn"
  }
}

run "redirect_action_to_https" {
  command = plan

  variables {
    default_action_type = "redirect"
    target_group_arn    = null
  }

  assert {
    condition     = aws_lb_listener.this.default_action[0].type == "redirect"
    error_message = "default_action must be 'redirect' when default_action_type=redirect"
  }

  assert {
    condition     = aws_lb_listener.this.default_action[0].redirect[0].port == "443"
    error_message = "Redirect must target port 443"
  }

  assert {
    condition     = aws_lb_listener.this.default_action[0].redirect[0].status_code == "HTTP_301"
    error_message = "Redirect must be 301 permanent"
  }
}
