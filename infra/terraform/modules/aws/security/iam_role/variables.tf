variable "role_name" {
  description = "Name of the IAM role"
  type        = string
}

variable "role_description" {
  description = "Description of the IAM role"
  type        = string
  default     = ""
}

variable "assume_role_policy" {
  description = "Trust policy document — who can assume this role (JSON string)"
  type        = string
}

variable "permission_boundary_arn" {
  description = "ARN of the existing permission boundary policy"
  type        = string
}

variable "tags" {
  description = "Tags to apply to the role"
  type        = map(string)
  default     = {}
}