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

variable "region" {
  description = "Terraform Region"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type for boots"
  type        = string
  default     = "t4g.micro"
}

variable "asg_min_size" {
  type    = number
  default = 1
}

variable "asg_max_size" {
  type    = number
  default = 1
}

variable "asg_desired_capacity" {
  type    = number
  default = 1
}

variable "domain_name" {
  description = "Root domain name for this env (used to build MAPS_URL)"
  type        = string
}

# --- Golden AMI (published to SSM by procal-config-1 Packer build) ---
variable "ami_ssm_prefix" {
  description = "SSM Parameter Store prefix holding per-service golden AMI IDs"
  type        = string
  default     = "/procal/g1/ami"
}

# --- SES (boots sends via the SES API directly, authenticated by its instance IAM role) ---
variable "email_from_address" {
  description = "Verified SES sender address"
  type        = string
}

variable "email_from_name" {
  type    = string
  default = "Project Cost Calculator"
}
