# Self-signed cert imported into ACM for non-prod ALB HTTPS (no CA / DNS validation).
resource "tls_private_key" "this" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "this" {
  private_key_pem = tls_private_key.this.private_key_pem

  subject {
    common_name  = var.common_name
    organization = var.organization
  }

  dns_names = length(var.dns_names) > 0 ? var.dns_names : [var.common_name]

  validity_period_hours = var.validity_period_hours
  early_renewal_hours   = var.early_renewal_hours

  allowed_uses = [
    "key_encipherment",
    "digital_signature",
    "server_auth",
  ]
}

resource "aws_acm_certificate" "this" {
  private_key      = tls_private_key.this.private_key_pem
  certificate_body = tls_self_signed_cert.this.cert_pem

  # ACM tag values can't contain '*'; strip the wildcard prefix for the Name tag.
  tags = merge(var.tags, { Name = replace(var.common_name, "*.", "") })

  lifecycle {
    create_before_destroy = true
  }
}
