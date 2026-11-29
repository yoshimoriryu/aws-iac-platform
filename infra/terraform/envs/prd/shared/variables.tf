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

variable "vpc_cidr" {
  description = "CIDR block of the VPC"
  type        = string
}

variable "region" {
  description = "Terraform Region"
  type        = string
}

variable "public_subnet_cidr_1" {
  description = "CIDR block for public subnet 1"
  type        = string
}

variable "subnet_cidr_1" {
  description = "CIDR block for private subnet 1"
  type        = string
}

variable "subnet_cidr_2" {
  description = "CIDR block for private subnet 2"
  type        = string
}

variable "availability_zone_1" {
  description = "Availability zone 1"
  type        = string
}

variable "availability_zone_2" {
  description = "Availability zone 2"
  type        = string
}

variable "sqs_visibility_timeout_seconds" {
  description = "SQS visibility timeout in seconds"
  type        = number
  default     = 30
}

variable "sqs_message_retention_seconds" {
  description = "SQS message retention in seconds"
  type        = number
  default     = 345600
}

variable "sqs_dlq_message_retention_seconds" {
  description = "SQS DLQ message retention in seconds"
  type        = number
  default     = 1209600
}

variable "sqs_max_receive_count" {
  description = "Max receive count before sending to DLQ"
  type        = number
  default     = 5
}

variable "permission_boundary_arn" {
  description = "ARN of the permission boundary policy"
  type        = string
}

variable "rds_engine" {
  description = "Database engine"
  type        = string
  default     = "postgres"
}

variable "rds_engine_version" {
  description = "Database engine version"
  type        = string
  default     = "15"
}

variable "rds_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t3.micro"
}

variable "rds_allocated_storage" {
  description = "Allocated storage in GB"
  type        = number
  default     = 20
}

variable "rds_parameter_group_family" {
  description = "DB parameter group family"
  type        = string
  default     = "postgres15"
}

variable "rds_parameters" {
  description = "List of DB parameters"
  type = list(object({
    name  = string
    value = string
  }))
  default = []
}

variable "rds_db_name" {
  description = "Name of the database"
  type        = string
}

variable "rds_username" {
  description = "Master username"
  type        = string
}

variable "artifacts_bucket" {
  description = "S3 bucket holding deploy artifacts for this env"
  type        = string
}

variable "rds_multi_az" {
  description = "Enable Multi-AZ"
  type        = bool
  default     = true
}

variable "rds_backup_retention_period" {
  description = "Backup retention in days"
  type        = number
  default     = 7
}

variable "skip_final_snapshot" {
  description = "Whether to skip the final snapshot before deletion"
  type        = bool
  default     = false
}

variable "final_snapshot_identifier" {
  description = "Name of the final snapshot before deletion"
  type        = string
  default     = null
}
variable "enable_rds_scheduler" {
  description = "Toggle the RDS stop/start cost-saving schedule"
  type        = bool
  default     = false
}

variable "schedule_timezone" {
  description = "IANA timezone for the RDS schedule cron expressions"
  type        = string
  default     = "Asia/Jakarta"
}

variable "rds_stop_schedule" {
  description = "Cron to STOP the RDS instance (default 20:00 Mon-Fri; off all weekend)"
  type        = string
  default     = "cron(0 20 ? * MON-FRI *)"
}

variable "rds_start_schedule" {
  description = "Cron to START the RDS instance (default 07:45 Mon-Fri, leads the 08:00 app ASG scale-up)"
  type        = string
  default     = "cron(45 7 ? * MON-FRI *)"
}
