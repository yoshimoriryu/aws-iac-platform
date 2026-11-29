variable "ami_id" {
  description = "EC2 AMI ID"
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
}

variable "instance_name" {
  description = "Terraform Instance Name"
  type        = string
}

variable "subnet_id" {
  description = "Terraform Instance Subnet ID"
  type        = string
}

variable "security_group_ids" {
  description = "List of security group IDs to associate with the EC2 instance"
  type        = list(string)
}

variable "iam_instance_profile_name" {
  description = "Name of the IAM instance profile to associate with the EC2 instance"
  type        = string
  default     = ""
}

variable "source_dest_check" {
  description = "Whether to enable source/destination checking on the instance"
  type        = bool
  default     = true
}

variable "associate_public_ip_address" {
  description = "Whether to associate a public IP address with the instance"
  type        = bool
  default     = false
}

variable "user_data" {
  description = "Cloud-init/user-data script (plain text). Null = none (default; other callers unaffected)."
  type        = string
  default     = null
}

variable "metadata_hop_limit" {
  description = "IMDSv2 PUT response hop limit. Default 1; set 2 to let containers on the box reach IMDS (e.g. a self-hosted docker runner)."
  type        = number
  default     = 1
}