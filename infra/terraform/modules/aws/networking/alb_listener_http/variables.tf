variable "alb_arn" {
  description = "ARN of the ALB to attach the listener to"
  type        = string
}

variable "default_action_type" {
  description = "Default action type: forward or redirect"
  type        = string
  default     = "forward"

  validation {
    condition     = contains(["forward", "redirect"], var.default_action_type)
    error_message = "default_action_type must be either forward or redirect"
  }
}

variable "target_group_arn" {
  description = "ARN of the target group to forward traffic to. Required when default_action_type is forward"
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to apply to the listener"
  type        = map(string)
  default     = {}
}