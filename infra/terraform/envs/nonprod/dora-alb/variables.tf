variable "application" {
  description = "Application name"
  type        = string
  default     = "procal"
}

variable "group_name" {
  description = "Group name"
  type        = string
  default     = "g1"
}

variable "environment" {
  description = "Environment scope for this shared layer"
  type        = string
  default     = "nonprod"
}

variable "region" {
  description = "AWS region"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR of the shared VPC (for the internal ALB security group)"
  type        = string
}

variable "domain_name" {
  description = "Root domain (cert SANs become *.dev.<domain> and *.stg.<domain>)"
  type        = string
}

variable "domain_zone_id" {
  description = "ID of the Route53 hosted zone for the domain (cert validation CNAMEs)"
  type        = string
}
