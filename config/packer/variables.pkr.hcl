variable "region" {
  type        = string
  default     = "ap-southeast-3"
  description = "AWS region to build the AMI in."
}

variable "instance_type" {
  type        = string
  default     = "t4g.small"
  description = "Build instance type. Must be arm64 to match the arm64 base AMI."
}

variable "ssh_username" {
  type        = string
  default     = "ubuntu"
  description = "SSH user for the Ubuntu base AMI."
}

variable "prom_url" {
  type        = string
  # Real endpoint as the default: the bake passes this via --extra-vars, which
  # OVERRIDES the (correct) role default — a placeholder here ships broken AMIs.
  default     = "http://monitoring.shared.procal-g1.example.com:9090/api/v1/write"
  description = "Grafana/Prometheus remote_write endpoint passed to the Alloy config."
}

# --- Base AMI build ---

variable "base_ami_name_prefix" {
  type        = string
  default     = "procal-g1-base-ubuntu2204-arm64"
  description = "Name prefix for the hardened base AMI produced by base.pkr.hcl."
}

# --- Per-service builds ---

variable "source_base_ami" {
  type        = string
  default     = ""
  description = "AMI ID of the hardened base AMI to use as source for per-service builds."
}

variable "svc_version" {
  type        = string
  default     = "0.0.0"
  description = "Service artifact version baked into the per-service AMI."
}

variable "artifacts_bucket" {
  type        = string
  default     = ""
  description = "S3 bucket holding service artifacts (maps, dora, boots)."
}

variable "ssm_prefix" {
  type        = string
  default     = "/procal/g1/ami"
  description = "SSM Parameter Store prefix for publishing built AMI IDs."
}

# --- Incremental base build ---

variable "source_ami" {
  type        = string
  default     = ""
  description = "Incremental base bake: start from this AMI (the previous base) instead of the upstream Ubuntu image."
}

variable "ansible_skip_tags" {
  type        = string
  default     = ""
  description = "Ansible tags to skip during the bake (incremental: 'hardening' — CIS is already baked into the source AMI)."
}
