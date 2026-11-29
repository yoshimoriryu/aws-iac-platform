variable "listener_arn" {
  description = "ARN of the (shared) listener to attach this rule to"
  type        = string
}

variable "priority" {
  description = "Rule priority on the listener (unique per listener)"
  type        = number
}

variable "target_group_arn" {
  description = "ARN of the target group to forward matching traffic to"
  type        = string
}

variable "host_headers" {
  description = "Host header values that match this rule (e.g. maps.dev.example.com)"
  type        = list(string)
}

variable "tags" {
  description = "Tags to apply to the listener rule"
  type        = map(string)
  default     = {}
}
