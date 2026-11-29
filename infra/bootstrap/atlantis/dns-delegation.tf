# In-band NS delegation of the subzone (parent zone is in this account).
variable "parent_dns_zone_name" { default = "example.com" }
variable "manage_ns_delegation" { default = true }

data "aws_route53_zone" "parent" {
  count        = var.manage_ns_delegation ? 1 : 0
  name         = var.parent_dns_zone_name
  private_zone = false
}

resource "aws_route53_record" "subzone_ns" {
  count   = var.manage_ns_delegation ? 1 : 0
  zone_id = data.aws_route53_zone.parent[0].zone_id
  name    = aws_route53_zone.shared.name
  type    = "NS"
  ttl     = 300
  records = aws_route53_zone.shared.name_servers
}
