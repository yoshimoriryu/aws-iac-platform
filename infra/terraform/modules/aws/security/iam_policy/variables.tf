variable "policy_name" {
  description = "Name of the IAM policy"
  type        = string
}

variable "policy_description" {
  description = "Description of the IAM policy"
  type        = string
  default     = ""
}

variable "policy_document" {
  description = "IAM policy document in JSON string"
  type        = string
}

variable "tags" {
  description = "Tags to apply to the policy"
  type        = map(string)
  default     = {}
}