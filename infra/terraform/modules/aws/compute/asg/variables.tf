variable "asg_name" {
  description = "Name of the Auto Scaling Group"
  type        = string
}

variable "min_size" {
  description = "Minimum number of instances in the ASG"
  type        = number
  default     = 1
}

variable "max_size" {
  description = "Maximum number of instances in the ASG"
  type        = number
  default     = 3
}

variable "desired_capacity" {
  description = "Desired number of instances in the ASG"
  type        = number
  default     = 1
}

variable "subnet_ids" {
  description = "List of subnet IDs to launch instances in"
  type        = list(string)
}

variable "target_group_arns" {
  description = "List of target group ARNs to attach to the ASG"
  type        = list(string)
  default     = []
}

variable "health_check_type" {
  description = "Health check type: EC2 or ELB"
  type        = string
  default     = "ELB"

  validation {
    condition     = contains(["EC2", "ELB"], var.health_check_type)
    error_message = "health_check_type must be either EC2 or ELB"
  }
}

variable "health_check_grace_period" {
  description = "Seconds after instance launch before checking health"
  type        = number
  default     = 300
}

variable "launch_template_id" {
  description = "ID of the launch template"
  type        = string
}

variable "launch_template_version" {
  description = "Version of the launch template"
  type        = string
  default     = "$Latest"
}

variable "min_healthy_percentage" {
  description = "Minimum percentage of healthy instances during refresh"
  type        = number
  default     = 50
}

variable "tags" {
  description = "Tags to apply to the ASG and propagate to instances"
  type        = map(string)
  default     = {}
}

variable "enable_scheduled_scaling" {
  description = "Park the ASG (scale to 0) off-hours and restore it on a schedule, to save cost"
  type        = bool
  default     = false
}

variable "scale_down_recurrence" {
  description = "Cron (in schedule_time_zone) for scaling the ASG to 0. Default: 20:00 Mon-Fri"
  type        = string
  default     = "0 20 * * 1-5"
}

variable "scale_up_recurrence" {
  description = "Cron (in schedule_time_zone) for restoring min/desired/max. Default: 08:00 Mon-Fri"
  type        = string
  default     = "0 8 * * 1-5"
}

variable "schedule_time_zone" {
  description = "IANA time zone the scaling cron expressions are evaluated in"
  type        = string
  default     = "Asia/Jakarta"
}