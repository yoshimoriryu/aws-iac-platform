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
  description = "Environment scope (shared access infra)"
  type        = string
  default     = "shared"
}

variable "region" {
  description = "AWS region"
  type        = string
}

variable "permission_boundary_arn" {
  description = "ARN of the permission boundary policy"
  type        = string
}

variable "instance_type" {
  description = "Instance type for the VPN/bastion"
  type        = string
  default     = "t4g.small"
}

variable "vpn_port" {
  description = "UDP port the VPN listens on (e.g. WireGuard 51820)"
  type        = number
  default     = 51820
}

variable "admin_cidrs" {
  description = "CIDRs allowed to SSH (break-glass; SSM preferred)"
  type        = list(string)
  default     = ["203.0.113.10/32"]
}
