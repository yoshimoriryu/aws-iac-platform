variable "target_group_name" {
  description = "Name of the target group"
  type        = string
}

variable "port" {
  description = "Port the targets receive traffic on"
  type        = number
}

variable "protocol" {
  description = "Protocol for routing traffic to targets (HTTP, HTTPS)"
  type        = string
  default     = "HTTP"
}

variable "vpc_id" {
  description = "ID of the VPC"
  type        = string
}

variable "target_type" {
  description = "Type of target (instance, ip, lambda)"
  type        = string
  default     = "instance"
}

variable "target_ids" {
  description = "List of target IDs to register (instance IDs, IPs, or Lambda ARNs)"
  type        = list(string)
  default     = []
}

variable "health_check_path" {
  description = "Destination for health check requests"
  type        = string
  default     = "/"
}

variable "health_check_port" {
  description = "Port for health check. Default traffic-port"
  type        = string
  default     = "traffic-port"
}

variable "health_check_protocol" {
  description = "Protocol for health check (HTTP, HTTPS)"
  type        = string
  default     = "HTTP"
}

variable "health_check_matcher" {
  description = "HTTP response codes to use when checking for a healthy target"
  type        = string
  default     = "200"
}

variable "health_check_interval" {
  description = "Seconds between health checks (5 to 300)"
  type        = number
  default     = 30
}

variable "health_check_timeout" {
  description = "Seconds to wait for a health check response (2 to 120)"
  type        = number
  default     = 5
}

variable "healthy_threshold" {
  description = "Consecutive successful health checks to mark target healthy (2 to 10)"
  type        = number
  default     = 3
}

variable "unhealthy_threshold" {
  description = "Consecutive failed health checks to mark target unhealthy (2 to 10)"
  type        = number
  default     = 3
}

variable "tags" {
  description = "Tags to apply to the target group"
  type        = map(string)
  default     = {}
}