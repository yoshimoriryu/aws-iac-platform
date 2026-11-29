variable "name" { type = string }
variable "vpc_id" { type = string }
variable "alb_subnet_ids" { type = list(string) }
variable "instance_subnet_id" { type = string }
variable "instance_profile_name" { type = string }
variable "domain_name" { type = string }
variable "route53_zone_id" { type = string }

variable "ami_id" {
  type    = string
  default = null
}
variable "instance_type" {
  type    = string
  default = "t4g.small"
}
variable "atlantis_port" {
  type    = number
  default = 4141
}
variable "user_data" {
  type    = string
  default = null
}

# Software layer (user_data path). If var.user_data is set it wins (caller-supplied
# script). Otherwise, when gitlab_secret_name is non-null the module renders the
# bundled cloud-init that installs Atlantis + terraform and pulls GitLab creds
# from Secrets Manager. Both null => bare AMI (pre-baked image path).
variable "repo_allowlist" {
  type    = string
  default = null
}
variable "gitlab_secret_name" {
  type    = string
  default = null
}
# LEGACY (Bitbucket era): no longer consumed by the bundled cloud-init; kept so
# existing callers don't break and the old secret stays referenced/undeleted.
variable "bitbucket_secret_name" {
  type    = string
  default = null
}
variable "region" {
  type    = string
  default = null
}
variable "atlantis_version" {
  type    = string
  default = "0.44.0" # latest stable (2026-06-10); >= v0.31 needed for Bitbucket Cloud webhook secrets
}
variable "terraform_version" {
  type    = string
  default = "1.10.5"
}

variable "conftest_version" {
  type    = string
  default = "0.56.0" # for Atlantis policy_check (conftest/OPA)
}

# GitLab usernames allowed to override a failing policy_check by approving.
# Empty => no override (a failing policy must be fixed in code).
variable "policy_check_owners" {
  type    = list(string)
  default = []
}

# GitLab.com outbound webhook egress ranges, per
# https://docs.gitlab.com/ee/user/gitlab_com/#ip-range — published as static
# CIDRs (no machine-readable feed like Atlassian's), so pinned here. Verify
# against the docs if webhooks suddenly stop arriving.
variable "gitlab_webhook_cidrs" {
  type    = list(string)
  default = ["34.74.90.64/28", "34.74.226.0/24"]
}

variable "tags" {
  type    = map(string)
  default = {}
}

# Extra CIDRs allowed to reach the ALB on 443 in addition to the Bitbucket
# webhook ranges (e.g. office IPs for browsing the Atlantis UI at its hostname).
variable "admin_cidrs" {
  type    = list(string)
  default = []
}

# Latest AL2023 arm64 AMI, same filter envs/shared uses; null falls back to it.
data "aws_ami" "al2023_arm64" {
  count       = var.ami_id == null ? 1 : 0
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-arm64"]
  }
  filter {
    name   = "architecture"
    values = ["arm64"]
  }
}

# Bitbucket Cloud webhook egress IP ranges, pulled LIVE at plan time from
# Atlassian's published list: https://ip-ranges.atlassian.com/
# We lock the public ALB's 443 ingress to these so only Bitbucket webhooks reach it.
# NOTE: the http data source is only fetched during plan/apply, not `terraform validate`.
data "http" "atlassian_ip_ranges" {
  url = "https://ip-ranges.atlassian.com/"
}

locals {
  ami_id = var.ami_id != null ? var.ami_id : data.aws_ami.al2023_arm64[0].id

  # Conftest/OPA policies baked onto the box (server-side = tamper-proof; a PR
  # cannot weaken them). filename => rego content.
  policy_files = { for f in fileset("${path.module}/policies", "*.rego") : f => file("${path.module}/policies/${f}") }

  # var.user_data wins; else render bundled cloud-init when a secret is wired; else null (bare AMI).
  user_data_rendered = var.user_data != null ? var.user_data : (
    var.gitlab_secret_name != null ? templatefile("${path.module}/templates/user_data.sh.tftpl", {
      atlantis_version   = var.atlantis_version
      terraform_version  = var.terraform_version
      gitlab_secret_name = var.gitlab_secret_name
      region             = var.region
      atlantis_url       = "https://${var.domain_name}"
      atlantis_port      = var.atlantis_port
      repo_allowlist     = var.repo_allowlist
      conftest_version   = var.conftest_version
      policy_files       = local.policy_files
      policy_owners      = var.policy_check_owners
      ai_summary_script  = file("${path.module}/templates/ai-plan-summary.sh")
    }) : null
  )

  # IPv4 CIDRs where product=bitbucket AND direction=egress.
  # Use the `cidr` field (full x.x.x.x/yy notation); `network` is the base address only.
  # Exclude IPv6 (any value containing ":").
  bitbucket_webhook_cidrs = toset([
    for item in jsondecode(data.http.atlassian_ip_ranges.response_body).items :
    item.cidr
    if contains(item.product, "bitbucket") && contains(item.direction, "egress") && !strcontains(item.cidr, ":")
  ])
}


resource "aws_security_group" "alb" {
  name        = "${var.name}-atlantis-alb-sg"
  description = "Public ALB for Atlantis"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-atlantis-alb-sg" })
}

# 443 ingress locked to current Bitbucket Cloud webhook egress ranges (see local above).
# LEGACY: kept post-GitLab-migration so nothing Bitbucket-era is torn down.
resource "aws_security_group_rule" "alb_ingress_https" {
  type              = "ingress"
  security_group_id = aws_security_group.alb.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = tolist(local.bitbucket_webhook_cidrs)
  description       = "https in from Bitbucket Cloud webhook egress IPs"
}

# 443 ingress from GitLab.com webhook egress ranges (static, see variable).
resource "aws_security_group_rule" "alb_ingress_https_gitlab" {
  type              = "ingress"
  security_group_id = aws_security_group.alb.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.gitlab_webhook_cidrs
  description       = "https in from GitLab.com webhook egress IPs"
}

# Extra admin ingress (office IPs etc.) so the UI is reachable at its hostname
# without an SSM tunnel. Codified so an Atlantis apply doesn't reap the access.
resource "aws_security_group_rule" "alb_ingress_https_admin" {
  count             = length(var.admin_cidrs) > 0 ? 1 : 0
  type              = "ingress"
  security_group_id = aws_security_group.alb.id
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = var.admin_cidrs
  description       = "https in from admin CIDRs"
}

resource "aws_security_group_rule" "alb_egress_to_atlantis" {
  type                     = "egress"
  security_group_id        = aws_security_group.alb.id
  from_port                = var.atlantis_port
  to_port                  = var.atlantis_port
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.atlantis.id
  description              = "to atlantis"
}

resource "aws_security_group" "atlantis" {
  name        = "${var.name}-atlantis-sg"
  description = "Atlantis EC2"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-atlantis-sg" })
}

resource "aws_security_group_rule" "atlantis_ingress_from_alb" {
  type                     = "ingress"
  security_group_id        = aws_security_group.atlantis.id
  from_port                = var.atlantis_port
  to_port                  = var.atlantis_port
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.alb.id
  description              = "from alb"
}

resource "aws_security_group_rule" "atlantis_egress_all" {
  type              = "egress"
  security_group_id = aws_security_group.atlantis.id
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "all out via nat"
}


resource "aws_acm_certificate" "atlantis" {
  domain_name       = var.domain_name
  validation_method = "DNS"
  tags              = merge(var.tags, { Name = "${var.name}-atlantis" })

  lifecycle { create_before_destroy = true }
}

resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.atlantis.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }

  zone_id         = var.route53_zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "atlantis" {
  certificate_arn         = aws_acm_certificate.atlantis.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}


resource "aws_lb" "atlantis" {
  name                       = "${var.name}-atlantis"
  internal                   = false
  load_balancer_type         = "application"
  subnets                    = var.alb_subnet_ids
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true # AWS-0052: strip non-conforming headers
  tags                       = var.tags
}

resource "aws_lb_target_group" "atlantis" {
  name        = "${var.name}-atlantis"
  port        = var.atlantis_port
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  health_check {
    path                = "/healthz"
    matcher             = "200"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    interval            = 15
    timeout             = 5
  }
}

resource "aws_lb_target_group_attachment" "atlantis" {
  target_group_arn = aws_lb_target_group.atlantis.arn
  target_id        = aws_instance.atlantis.id
  port             = var.atlantis_port
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.atlantis.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.atlantis.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.atlantis.arn
  }
}

resource "aws_lb_listener" "http_redirect" {
  load_balancer_arn = aws_lb.atlantis.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}


resource "aws_route53_record" "atlantis" {
  zone_id = var.route53_zone_id
  name    = var.domain_name
  type    = "A"

  alias {
    name                   = aws_lb.atlantis.dns_name
    zone_id                = aws_lb.atlantis.zone_id
    evaluate_target_health = true
  }
}

# NOTE: user_data is null by default (pre-baked AMI), so NAT egress readiness at
# boot doesn't matter. If user_data is ever set to do network I/O, this instance
# must depend on the private route-table association + NAT gateway, or it can
# boot before egress exists.
#
# IAM: this instance uses the mentor-provided instance_profile_name
# (learner-atlantis-instance-profile) — boundary-free so it can run terraform
# apply. The module deliberately does NOT create an IAM role.
resource "aws_instance" "atlantis" {
  ami                         = local.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.instance_subnet_id
  iam_instance_profile        = var.instance_profile_name
  vpc_security_group_ids      = [aws_security_group.atlantis.id]
  associate_public_ip_address = false
  user_data                   = local.user_data_rendered
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[a-z]+[0-9]+g", var.instance_type))
      error_message = "instance_type must be arm64/graviton (e.g. t4g.small)."
    }
    # The rendered cloud-init needs region + allowlist to produce a working server.
    precondition {
      condition     = var.gitlab_secret_name == null || (var.region != null && var.repo_allowlist != null)
      error_message = "When gitlab_secret_name is set, region and repo_allowlist are required."
    }
  }

  tags = merge(var.tags, { Name = "${var.name}-atlantis" })
}


output "alb_dns_name" { value = aws_lb.atlantis.dns_name }
output "alb_zone_id" { value = aws_lb.atlantis.zone_id }
output "atlantis_url" { value = "https://${var.domain_name}" }
output "instance_id" { value = aws_instance.atlantis.id }
output "target_group_arn" { value = aws_lb_target_group.atlantis.arn }
output "acm_certificate_arn" { value = aws_acm_certificate_validation.atlantis.certificate_arn }
output "alb_sg_id" { value = aws_security_group.alb.id }
output "atlantis_sg_id" { value = aws_security_group.atlantis.id }
