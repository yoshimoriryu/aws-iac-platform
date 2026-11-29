variable "secret_name" {
  description = "Name of the secret"
  type        = string
}

variable "description" {
  description = "Description of the secret"
  type        = string
  default     = ""
}

variable "recovery_window_in_days" {
  description = "Days to recover secret after deletion (0 to delete immediately, 7-30 for recovery window)"
  type        = number
  default     = 7
}

variable "secret_string" {
  description = "Secret value to store as a JSON string"
  type        = string
  sensitive   = true
}

variable "tags" {
  description = "Tags to apply to the secret"
  type        = map(string)
  default     = {}
}