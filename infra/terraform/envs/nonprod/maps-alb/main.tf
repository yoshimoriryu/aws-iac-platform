# Internal ALB shared by dev + stg maps. Per-env apps attach host-based forward
# rules (maps.dev.<domain> / maps.stg.<domain>) to the HTTPS listener below.
data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    bucket = "procal-g1-dev-tfstate"
    key    = "shared/terraform.tfstate"
    region = var.region
  }
}

locals {
  name = "${var.application}-${var.group_name}-nonprod-maps"
  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "alb_sg" {
  source = "../../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-alb-sg"
  description         = "Internal ALB shared by dev+stg maps"
  vpc_id              = data.terraform_remote_state.shared.outputs.vpc_id

  ingress_rules = [
    {
      description = "HTTP from within VPC"
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
      cidr_ipv4   = var.vpc_cidr
    },
    {
      description = "HTTPS from within VPC"
      ip_protocol = "tcp"
      from_port   = 443
      to_port     = 443
      cidr_ipv4   = var.vpc_cidr
    }
  ]

  egress_rules = [
    {
      description = "Allow all outbound"
      ip_protocol = "-1"
      from_port   = -1
      to_port     = -1
      cidr_ipv4   = "0.0.0.0/0"
    }
  ]

  tags = local.tags
}

# TLS for both nonprod envs on the one shared ALB: one DNS-validated wildcard
# cert covering *.dev.<domain> + *.stg.<domain> (replaces the old self-signed
# import, which browsers/clients rightly refused to trust). Same issue+validate
# pattern as prd apps/dora and bootstrap/atlantis.
resource "aws_acm_certificate" "this" {
  domain_name               = "*.dev.${var.domain_name}"
  subject_alternative_names = ["*.stg.${var.domain_name}"]
  validation_method         = "DNS"

  # Renewals/replacements mint the new cert before the old one is released so
  # the HTTPS listener is never left pointing at a deleted cert.
  lifecycle {
    create_before_destroy = true
  }

  tags = local.tags
}

# One validation CNAME per unique validated name (for_each keyed by domain
# dedupes when ACM asks for the same record twice). allow_overwrite because the
# dora-alb stack requests the identical SANs and therefore writes the exact
# same CNAMEs into this zone — last writer wins, the value is identical anyway.
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.this.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }

  zone_id         = var.domain_zone_id
  name            = each.value.name
  type            = each.value.type
  ttl             = 60
  records         = [each.value.record]
  allow_overwrite = true
}

# Blocks until ACM sees the CNAMEs and issues — the listener below references
# this resource's certificate_arn so it never attaches an unissued cert.
resource "aws_acm_certificate_validation" "this" {
  certificate_arn         = aws_acm_certificate.this.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

module "alb" {
  source = "../../../modules/aws/networking/alb"

  alb_name           = "${local.name}-alb"
  internal           = true
  security_group_ids = [module.alb_sg.security_group_id]
  subnet_ids         = data.terraform_remote_state.shared.outputs.alb_private_subnet_ids

  enable_deletion_protection = false
  enable_http2               = true
  idle_timeout               = 60
  access_logs_enabled        = false

  tags = local.tags
}

# Default action 404; dev/stg maps apps add host-based forward rules.
resource "aws_lb_listener" "https" {
  load_balancer_arn = module.alb.alb_arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.this.certificate_arn

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "no matching host rule"
      status_code  = "404"
    }
  }

  tags = local.tags
}

module "http_redirect" {
  source = "../../../modules/aws/networking/alb_listener_http"

  alb_arn             = module.alb.alb_arn
  default_action_type = "redirect"
  tags                = local.tags
}
