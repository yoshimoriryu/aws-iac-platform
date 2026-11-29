# TLS-everywhere for the shared tooling UIs: one internal ALB fronting
# SonarQube (sonar.shared) and Grafana (grafana.shared) with a real,
# DNS-validated ACM cert — replaces plain-HTTP direct-to-instance access.
#
# Scope note: ONLY the two human-facing UIs move behind the ALB. The
# monitoring.shared record stays an A record on the box's private IP because
# every box's boot config ships telemetry straight at
# monitoring.shared:9090 (remote-write) and :4318 (OTLP) — non-HTTP-UI ports
# the ALB does not listen on. Re-pointing that name would break ingest fleet-wide.

# ---- placement ----------------------------------------------------------------

# The ALB needs subnets in 2 AZs; this env's own tooling subnet is single-AZ
# (3b — see network.tf). The group network stack (terraform/shared) already
# carved dedicated 2-AZ ALB subnets for exactly this purpose (the nonprod
# dora/maps ALBs live there too). Looked up by tag, same decoupled pattern as
# data.aws_subnet.public_3b in network.tf — no TF-state/apply-ordering coupling.
data "aws_subnet" "alb_private_3a" {
  filter {
    name   = "tag:Name"
    values = ["${var.application}-${var.group_name}-alb-private-3a"]
  }
}

data "aws_subnet" "alb_private_3b" {
  filter {
    name   = "tag:Name"
    values = ["${var.application}-${var.group_name}-alb-private-3b"]
  }
}

# ---- security group -----------------------------------------------------------

module "tooling_alb_sg" {
  source = "../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-tooling-alb-sg"
  description         = "Internal ALB for shared tooling UIs (sonarqube + grafana)"
  vpc_id              = var.vpc_id
  # In-VPC sources only (VPN clients arrive MASQUERADEd as the VPN box's
  # private IP) — same convention as the tooling boxes' own SGs. Port 80 is
  # open only so the redirect-to-HTTPS listener is reachable.
  ingress_rules = [
    {
      description = "HTTPS from in-VPC (incl. VPN clients via MASQUERADE)"
      ip_protocol = "tcp"
      from_port   = 443
      to_port     = 443
      cidr_ipv4   = var.vpc_cidr
    },
    {
      description = "HTTP from in-VPC (301 redirect to HTTPS only)"
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
      cidr_ipv4   = var.vpc_cidr
    }
  ]
  egress_rules = local.egress_all
  tags         = merge(local.common_tags, { Name = "${local.name}-tooling-alb-sg" })
}

# ALB -> target reach needs no new ingress on the boxes: the ALB nodes sit in
# in-VPC subnets, so the existing 9000 (sonarqube_sg) and 3000 (monitoring_sg)
# from-var.vpc_cidr rules already cover their health checks and forwards.

# ---- certificate --------------------------------------------------------------

# One DNS-validated WILDCARD cert for the tooling ALB (was sonar+grafana SANs:
# every public issuance is written to Certificate Transparency logs, so the
# explicit SANs published our internal hostnames to crt.sh — the wildcard logs
# only "*.shared…", no service names, and covers future tooling UIs for free).
# Key never leaves ACM, so the classic wildcard blast-radius concern doesn't
# apply. Same issue+validate pattern as prd apps/dora and the nonprod ALBs
# (which are already wildcards for the same reason). Split-horizon note: the
# validation CNAME below MUST stay in the PUBLIC zone (var.domain_zone_id) —
# ACM validates and renews via public DNS — even though the service records
# themselves live in the private zone (private-zone.tf).
resource "aws_acm_certificate" "tooling" {
  domain_name       = "*.${var.domain_name}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.common_tags, { Name = "${local.name}-tooling-cert" })
}

resource "aws_route53_record" "tooling_cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.tooling.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }

  zone_id = var.domain_zone_id
  name    = each.value.name
  type    = each.value.type
  ttl     = 60
  records = [each.value.record]
}

resource "aws_acm_certificate_validation" "tooling" {
  certificate_arn         = aws_acm_certificate.tooling.arn
  validation_record_fqdns = [for r in aws_route53_record.tooling_cert_validation : r.fqdn]
}

# ---- target groups ------------------------------------------------------------

# Instance targets survive the boxes' stop/start schedule (instance id is
# stable across stop/start) and follow AMI-driven box replacements in the same
# apply (target_ids re-resolve to the new instance id).

module "sonarqube_target_group" {
  source = "../../modules/aws/networking/target_group"

  target_group_name = "${local.name}-sonarqube-tg"
  port              = 9000
  protocol          = "HTTP"
  vpc_id            = var.vpc_id
  target_type       = "instance"
  target_ids        = [module.sonarqube.instance_id]

  # Unauthenticated liveness endpoint; returns 200 with {"status":"UP"} once
  # SonarQube is actually serving (503 while STARTING, so no early traffic).
  health_check_path    = "/api/system/status"
  health_check_matcher = "200"

  tags = merge(local.common_tags, { Name = "${local.name}-sonarqube-tg" })
}

module "grafana_target_group" {
  source = "../../modules/aws/networking/target_group"

  target_group_name = "${local.name}-grafana-tg"
  port              = 3000
  protocol          = "HTTP"
  vpc_id            = var.vpc_id
  target_type       = "instance"
  target_ids        = [module.monitoring.instance_id]

  # Grafana's unauthenticated health endpoint (200 when DB is reachable).
  health_check_path    = "/api/health"
  health_check_matcher = "200"

  tags = merge(local.common_tags, { Name = "${local.name}-grafana-tg" })
}

# ---- ALB + listeners ----------------------------------------------------------

module "tooling_alb" {
  source = "../../modules/aws/networking/alb"

  alb_name = "${local.name}-tooling-alb"
  # Internal-only: tooling UIs are private (VPN / in-VPC), like everything
  # else in this env.
  internal           = true
  security_group_ids = [module.tooling_alb_sg.security_group_id]
  subnet_ids = [
    data.aws_subnet.alb_private_3a.id,
    data.aws_subnet.alb_private_3b.id,
  ]

  enable_deletion_protection = false
  enable_http2               = true
  idle_timeout               = 60
  access_logs_enabled        = false

  tags = merge(local.common_tags, { Name = "${local.name}-tooling-alb" })
}

# Default action -> sonarqube; grafana peels off by host header below.
module "tooling_https_listener" {
  source = "../../modules/aws/networking/alb_listener_https"

  alb_arn          = module.tooling_alb.alb_arn
  certificate_arn  = aws_acm_certificate_validation.tooling.certificate_arn
  target_group_arn = module.sonarqube_target_group.target_group_arn

  tags = local.common_tags
}

module "grafana_listener_rule" {
  source = "../../modules/aws/networking/alb_listener_rule"

  listener_arn     = module.tooling_https_listener.listener_arn
  priority         = 10
  target_group_arn = module.grafana_target_group.target_group_arn
  host_headers     = ["grafana.${var.domain_name}"]

  tags = local.common_tags
}

# Old bookmarks / http:// links keep working: 301 to HTTPS.
module "tooling_http_listener" {
  source = "../../modules/aws/networking/alb_listener_http"

  alb_arn             = module.tooling_alb.alb_arn
  default_action_type = "redirect"

  tags = local.common_tags
}

# ---- DNS ----------------------------------------------------------------------

# NEW name for the Grafana UI. Deliberately distinct from monitoring.shared
# (which stays A -> private IP for the telemetry ports — see header comment):
# humans use https://grafana.shared..., agents keep shipping to
# monitoring.shared:9090/:4318 direct-to-instance.
# Split-horizon: record lives in the PRIVATE zone (private-zone.tf) so the
# internal name stops resolving publicly; the public zone keeps only the ACM
# validation CNAMEs above (still on var.domain_zone_id).
module "grafana_dns" {
  source = "../../modules/aws/networking/route53"

  zone_id      = aws_route53_zone.private.zone_id
  record_name  = "grafana.${var.domain_name}"
  alb_dns_name = module.tooling_alb.alb_dns_name
  alb_zone_id  = module.tooling_alb.alb_zone_id
}

# sonar.shared's flip from A-private-IP to A-alias -> this ALB lives on the
# existing aws_route53_record.sonarqube in main.tf (in-place UPSERT, keeps the
# resource address).
