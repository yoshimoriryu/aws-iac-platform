variable "queue_name" {
  description = "Base name of the SQS queue"
  type        = string
}

variable "visibility_timeout_seconds" {
  description = "Visibility timeout in seconds (0 to 43200). Default 30"
  type        = number
  default     = 30
}

variable "delay_seconds" {
  description = "Delay delivery of messages in seconds (0 to 900). Default 0"
  type        = number
  default     = 0
}

variable "receive_wait_time_seconds" {
  description = "Long polling wait time in seconds (0 to 20). Default 0"
  type        = number
  default     = 0
}

variable "max_message_size" {
  description = "Max message size in bytes (1024 to 262144). Default 262144 (256KB)"
  type        = number
  default     = 262144
}

variable "message_retention_seconds" {
  description = "Main queue message retention in seconds. Default 345600 (4 days)"
  type        = number
  default     = 345600
}

variable "dlq_message_retention_seconds" {
  description = "DLQ message retention in seconds. Default 1209600 (14 days)"
  type        = number
  default     = 1209600
}

variable "max_receive_count" {
  description = "Number of times a message is received before sent to DLQ. Default 5"
  type        = number
  default     = 5
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}