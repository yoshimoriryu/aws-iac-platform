variable "application" {
  description = "Application name"
  type        = string
}

variable "group_name" {
  description = "Group name"
  type        = string
}

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "permission_boundary_arn" {
  description = "ARN of the permission boundary policy"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type for dora servers"
  type        = string
  default     = "t4g.small"
}

variable "asg_min_size" {
  description = "Minimum number of instances in the ASG"
  type        = number
  default     = 1
}

variable "asg_max_size" {
  description = "Maximum number of instances in the ASG"
  type        = number
  default     = 3
}

variable "asg_desired_capacity" {
  description = "Desired number of instances in the ASG"
  type        = number
  default     = 1
}

variable "region" {
  description = "Terraform Region"
  type        = string
}

variable "domain_name" {
  description = "Root domain name"
  type        = string
}

variable "domain_zone_id" {
  description = "ID of the Route53 hosted zone for the domain"
  type        = string
}

variable "listener_rule_priority" {
  description = "Priority of this env's host rule on the shared ALB listener"
  type        = number
}

variable "enable_asg_schedule" {
  description = "Scale this app's ASG to 0 off-hours (nights + weekends) to save cost"
  type        = bool
  default     = false
}

# --- Dora runtime config (published to SSM /procal/g1/<env>/dora/config/*) ---
# The baked boot oneshot reads these at first boot to render /etc/procal-dora.env.
# rds_host is sourced from the shared layer's rds_endpoint output (remote_state).

variable "maps_url" {
  description = "Base URL of the maps service the dora app calls"
  type        = string
}

variable "bootstrap_admin_email" {
  description = "Email for the bootstrap admin user"
  type        = string
}

variable "bootstrap_admin_name" {
  description = "Display name for the bootstrap admin user"
  type        = string
  default     = "Admin"
}

variable "bootstrap_pm_email" {
  description = "Email for the bootstrap PM user"
  type        = string
}

variable "bootstrap_pm_name" {
  description = "Display name for the bootstrap PM user"
  type        = string
  default     = "PM"
}

variable "bootstrap_approver_email" {
  description = "Email for the bootstrap approver user"
  type        = string
}

variable "bootstrap_approver_name" {
  description = "Display name for the bootstrap approver user"
  type        = string
  default     = "Approver"
}
