variable "alb_name" {
  description = "Name of the ALB"
  type        = string
}

variable "internal" {
  description = "Whether the ALB is internal or internet-facing"
  type        = bool
  default     = false
}

variable "security_group_ids" {
  description = "List of security group IDs to attach to the ALB"
  type        = list(string)
}

variable "subnet_ids" {
  description = "List of subnet IDs to attach to the ALB (minimum 2 from different AZs)"
  type        = list(string)
}

variable "enable_deletion_protection" {
  description = "Prevent ALB from being deleted via API. Default false"
  type        = bool
  default     = false
}

variable "enable_http2" {
  description = "Enable HTTP/2. Default true"
  type        = bool
  default     = true
}

variable "idle_timeout" {
  description = "Idle timeout in seconds. Default 60"
  type        = number
  default     = 60
}

variable "access_logs_bucket" {
  description = "S3 bucket name for ALB access logs"
  type        = string
  default     = ""
}

variable "access_logs_prefix" {
  description = "S3 bucket prefix for ALB access logs"
  type        = string
  default     = ""
}

variable "access_logs_enabled" {
  description = "Enable ALB access logs. Default false"
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags to apply to the ALB"
  type        = map(string)
  default     = {}
}