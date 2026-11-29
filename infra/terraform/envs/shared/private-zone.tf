# Split-horizon DNS: a PRIVATE hosted zone with the SAME name as the public
# group zone (procal-g1.example.com). In-VPC clients hit the VPC
# resolver, which prefers this zone for any record it holds; the internet
# keeps resolving via the public zone only.
#
# Why: internal service records (sonar/grafana/monitoring/maps.dev|stg/
# dora.*) used to live in the PUBLIC zone, so anyone could nslookup our
# internal hostnames and 10.x addresses. This change moves those records
# here, so they resolve only in-VPC / over VPN. The public zone STAYS — it
# must keep serving the ACM DNS-validation CNAMEs (cert renewals) and the
# truly public endpoints (atlantis, prd maps).
#
# VPN caveat: WireGuard clients must send DNS for this domain to the VPC
# resolver (10.1.0.2) or internal names stop resolving on laptops once the
# public records are removed.
resource "aws_route53_zone" "private" {
  # The GROUP apex, not this env's shared.* subdomain — one private zone
  # serves every env's internal records (mirrors the single flat public zone).
  name = "procal-g1.example.com"

  vpc {
    vpc_id = var.vpc_id
  }

  # Records are managed by each service's own stack (same ownership model as
  # the public zone); this stack only owns the zone itself.
  lifecycle {
    ignore_changes = [vpc] # future extra VPC associations shouldn't churn here
  }

  tags = merge(local.common_tags, { Name = "${var.application}-${var.group_name}-private-zone" })
}

output "private_zone_id" {
  description = "Zone ID of the split-horizon private zone (consumed by app stacks via data lookup or tfvars)"
  value       = aws_route53_zone.private.zone_id
}

# The private zone SHADOWS the whole domain in-VPC (no fallthrough to public),
# so PUBLIC endpoints need private-zone records too or in-VPC clients get
# NXDOMAIN for them. maps (prd) lives in its own stack; atlantis's stack
# (bootstrap/atlantis) is applied locally outside Atlantis, so its private
# record is housed HERE next to the zone it depends on.
data "aws_lb" "atlantis" {
  name = "procal-g1-atlantis"
}

module "atlantis_private_dns" {
  source = "../../modules/aws/networking/route53"

  zone_id      = aws_route53_zone.private.zone_id
  record_name  = "atlantis.procal-g1.example.com"
  alb_dns_name = data.aws_lb.atlantis.dns_name
  alb_zone_id  = data.aws_lb.atlantis.zone_id
}
