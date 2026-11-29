variable "alb_arn" {
  description = "ARN of the ALB to attach the listener to"
  type        = string
}

variable "certificate_arn" {
  description = "ARN of the SSL certificate from ACM"
  type        = string
}

variable "ssl_policy" {
  description = "SSL policy for the HTTPS listener"
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "target_group_arn" {
  description = "ARN of the target group to forward traffic to"
  type        = string
}

variable "tags" {
  description = "Tags to apply to the listener"
  type        = map(string)
  default     = {}
}