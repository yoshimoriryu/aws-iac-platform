variable "zone_id" {
  description = "ID of the Route53 hosted zone"
  type        = string
}

variable "record_name" {
  description = "DNS record name (e.g. maps.procal.com)"
  type        = string
}

variable "alb_dns_name" {
  description = "DNS name of the ALB"
  type        = string
}

variable "alb_zone_id" {
  description = "Canonical hosted zone ID of the ALB (for alias record)"
  type        = string
}