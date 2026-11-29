mock_provider "aws" {}

variables {
  security_group_name = "test-sg"
  vpc_id              = "vpc-0123456789abcdef0"
  description         = "test sg"
}

run "name_and_vpc_passed_through" {
  command = plan

  assert {
    condition     = aws_security_group.this.name == "test-sg"
    error_message = "SG name must equal var.security_group_name"
  }

  assert {
    condition     = aws_security_group.this.vpc_id == "vpc-0123456789abcdef0"
    error_message = "SG vpc_id must equal var.vpc_id"
  }
}

run "no_rules_by_default" {
  command = plan

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.this) == 0
    error_message = "No ingress rules must exist when ingress_rules is empty"
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.this) == 0
    error_message = "No egress rules must exist when egress_rules is empty"
  }
}

run "ingress_and_egress_rules_created" {
  command = plan

  variables {
    ingress_rules = [
      {
        description = "Allow HTTP"
        ip_protocol = "tcp"
        from_port   = 80
        to_port     = 80
        cidr_ipv4   = "0.0.0.0/0"
      },
      {
        description = "Allow HTTPS"
        ip_protocol = "tcp"
        from_port   = 443
        to_port     = 443
        cidr_ipv4   = "0.0.0.0/0"
      }
    ]
    egress_rules = [
      {
        description = "All outbound"
        ip_protocol = "-1"
        from_port   = -1
        to_port     = -1
        cidr_ipv4   = "0.0.0.0/0"
      }
    ]
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.this) == 2
    error_message = "Two ingress rules must be created"
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.this) == 1
    error_message = "One egress rule must be created"
  }
}

run "referenced_sg_supported" {
  command = plan

  variables {
    ingress_rules = [
      {
        description                  = "From peer SG"
        ip_protocol                  = "tcp"
        from_port                    = 3306
        to_port                      = 3306
        referenced_security_group_id = "sg-0123456789abcdef0"
      }
    ]
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.this["From peer SG"].referenced_security_group_id == "sg-0123456789abcdef0"
    error_message = "referenced_security_group_id must pass through"
  }
}
