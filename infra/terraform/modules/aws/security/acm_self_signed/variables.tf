variable "common_name" {
  description = "Primary CN/DNS name for the self-signed cert (e.g. *.dev.procal-g1...)"
  type        = string
}

variable "dns_names" {
  description = "SANs for the cert. Defaults to [common_name] when empty."
  type        = list(string)
  default     = []
}

variable "organization" {
  description = "Subject organization"
  type        = string
  default     = "Procal G1"
}

variable "validity_period_hours" {
  description = "Cert validity in hours (default 1 year)"
  type        = number
  default     = 8760
}

variable "early_renewal_hours" {
  description = "Hours before expiry that a new cert is generated on next apply"
  type        = number
  default     = 720
}

variable "tags" {
  description = "Tags applied to the imported ACM cert"
  type        = map(string)
  default     = {}
}
