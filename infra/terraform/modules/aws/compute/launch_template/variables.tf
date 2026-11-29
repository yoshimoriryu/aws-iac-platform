variable "launch_template_name" {
  description = "Name of the launch template"
  type        = string
}

variable "description" {
  description = "Description of the launch template"
  type        = string
  default     = ""
}

variable "ami_id" {
  description = "AMI ID for the instances"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
}

variable "key_name" {
  description = "Key pair name for SSH access"
  type        = string
  default     = null
}

variable "security_group_ids" {
  description = "List of security group IDs to attach to the instances"
  type        = list(string)
}

variable "iam_instance_profile_arn" {
  description = "ARN of the IAM instance profile to attach to the instances"
  type        = string
  default     = null
}

variable "volume_size" {
  description = "Size of the root EBS volume in GB"
  type        = number
  default     = 20
}

variable "volume_type" {
  description = "Type of the root EBS volume"
  type        = string
  default     = "gp3"
}

variable "enable_monitoring" {
  description = "Enable detailed CloudWatch monitoring"
  type        = bool
  default     = false
}

variable "user_data" {
  description = "User data script to run on instance launch"
  type        = string
  default     = null
}

variable "metadata_options" {
  description = "Instance metadata (IMDS) options. Defaults enforce IMDSv2 (http_tokens=required). Set instance_metadata_tags=enabled to expose instance tags via IMDS so boot scripts can read them with no IAM."
  type = object({
    http_endpoint               = optional(string, "enabled")
    http_tokens                 = optional(string, "required")
    http_put_response_hop_limit = optional(number, 1)
    instance_metadata_tags      = optional(string, "disabled")
  })
  default = {}
}

variable "tags" {
  description = "Tags to apply to the launch template and instances"
  type        = map(string)
  default     = {}
}