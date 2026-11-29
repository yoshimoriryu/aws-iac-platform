variable "application" {
  description = "Application name"
  type        = string
}

variable "group_name" {
  description = "Group name"
  type        = string
}

variable "environment" {
  description = "Environment name (shared — group-level, cross-env tooling)"
  type        = string
}

variable "region" {
  description = "AWS region"
  type        = string
}

variable "vpc_id" {
  description = "ID of the existing shared VPC"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block of the VPC"
  type        = string
}

variable "internet_gateway_id" {
  description = "ID of the existing internet gateway (passed to subnet module; unused for private subnets)"
  type        = string
}

variable "availability_zone" {
  description = "AZ for the tooling subnet (3b: 3a NAT-gateway quota is full)"
  type        = string
  default     = "ap-southeast-3b"
}

variable "tooling_subnet_cidr" {
  description = "CIDR for the private tooling subnet (free /26 in the shared VPC)"
  type        = string
}

variable "permission_boundary_arn" {
  description = "ARN of the permission boundary every role must carry (LearnerRoleBoundary-Ch1)"
  type        = string
}

variable "monitoring_ami_id" {
  description = "Pinned AMI for the monitoring box; empty -> latest al2023 arm64 (floating fallback, see main.tf)"
  type        = string
  default     = ""
}

variable "runner_ami_id" {
  description = "Pinned AMI for the runner box; empty -> latest al2023 arm64 (floating fallback, see main.tf)"
  type        = string
  default     = ""
}

variable "ai_ami_id" {
  description = "Pinned AMI for the AI box; empty -> latest al2023 arm64 (floating fallback, see main.tf)"
  type        = string
  default     = ""
}

variable "domain_name" {
  description = "Domain suffix for shared-tooling DNS records (e.g. shared.procal-g1.example.com)"
  type        = string
}

variable "domain_zone_id" {
  description = "ID of the Route53 hosted zone for the domain"
  type        = string
}

variable "monitoring_instance_type" {
  description = "Instance type for the monitoring (Grafana/Prometheus/Loki) box"
  type        = string
  default     = "t4g.medium"
}

variable "sonarqube_instance_type" {
  description = "Instance type for the sonarqube box"
  type        = string
  default     = "t4g.medium"
}

variable "runner_instance_type" {
  description = "Instance type for the self-hosted runner box"
  type        = string
  default     = "t4g.medium"
}

variable "ai_instance_type" {
  description = "Instance type for the shared AI box"
  type        = string
  default     = "t4g.medium"
}

variable "monitoring_data_volume_size" {
  description = "Persistent gp3 data volume (GiB) for monitoring"
  type        = number
  default     = 30
}

variable "ai_data_volume_size" {
  description = "Persistent gp3 data volume (GiB) for the shared AI box (models/vectors/etc.)"
  type        = number
  default     = 20
}

# ---- cost-saving stop/start schedule ----
variable "enable_scheduler" {
  description = "Toggle the stop/start schedules"
  type        = bool
  default     = true
}

variable "runner_scheduled" {
  description = "Include the Bitbucket runner in the stop/start schedule. Default false: off-hours CI needs the runner up 24/7 (a stopped runner fails every night/weekend pipeline). Set true to re-include it and reclaim its off-hours compute saving."
  type        = bool
  default     = false
}

variable "ai_scheduled" {
  description = "Include the shared AI box in the stop/start schedule. Default false: stays 24/7 during manual setup so an off-hours stop doesn't cut an SSM session or half-finished install. Flip to true once the box is stable to reclaim off-hours compute."
  type        = bool
  default     = false
}

variable "schedule_timezone" {
  description = "IANA timezone for the schedule cron expressions"
  type        = string
  default     = "Asia/Jakarta"
}

variable "start_schedule" {
  description = "Cron to START the tooling boxes (default 08:00 Mon-Fri)"
  type        = string
  default     = "cron(0 8 ? * MON-FRI *)"
}

variable "stop_schedule" {
  description = "Cron to STOP the tooling boxes (default 20:00 Mon-Fri; off all weekend)"
  type        = string
  default     = "cron(0 20 ? * MON-FRI *)"
}

# Bootstrap (Atlantis) state — read for the single shared group NAT gateway.
variable "bootstrap_state_bucket" {
  description = "S3 bucket holding the bootstrap/atlantis state"
  type        = string
  default     = "procal-g1-dev-tfstate"
}

variable "bootstrap_state_key" {
  description = "State key for the bootstrap/atlantis stack"
  type        = string
  default     = "bootstrap/atlantis/terraform.tfstate"
}

variable "artifacts_bucket_name" {
  description = "S3 bucket holding service artifacts packer pulls at bake time"
  type        = string
  default     = "procal-g1-artifacts"
}
