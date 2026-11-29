mock_provider "aws" {}

variables {
  alb_arn          = "arn:aws:elasticloadbalancing:ap-southeast-3:123456789012:loadbalancer/app/test-alb/1234567890abcdef"
  certificate_arn  = "arn:aws:acm:ap-southeast-3:123456789012:certificate/aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
  target_group_arn = "arn:aws:elasticloadbalancing:ap-southeast-3:123456789012:targetgroup/test-tg/1234567890abcdef"
}

run "listens_on_port_443_https" {
  command = plan

  assert {
    condition     = aws_lb_listener.this.port == 443
    error_message = "HTTPS listener must use port 443"
  }

  assert {
    condition     = aws_lb_listener.this.protocol == "HTTPS"
    error_message = "HTTPS listener must use protocol HTTPS"
  }
}

run "certificate_attached" {
  command = plan

  assert {
    condition     = aws_lb_listener.this.certificate_arn == var.certificate_arn
    error_message = "certificate_arn must pass through to the listener"
  }
}

run "modern_tls_policy_default" {
  command = plan

  assert {
    condition     = aws_lb_listener.this.ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "SSL policy default must be TLS 1.3+1.2 modern profile"
  }
}

run "forward_default_action" {
  command = plan

  assert {
    condition     = aws_lb_listener.this.default_action[0].type == "forward"
    error_message = "default_action type must be 'forward'"
  }

  assert {
    condition     = aws_lb_listener.this.default_action[0].target_group_arn == var.target_group_arn
    error_message = "default_action must forward to provided target_group_arn"
  }
}
