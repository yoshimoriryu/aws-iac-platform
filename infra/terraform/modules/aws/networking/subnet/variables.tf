variable "subnet_name" {
  description = "Name used for tagging"
  type        = string
}

variable "vpc_id" {
  description = "ID of the existing VPC"
  type        = string
}

variable "internet_gateway_id" {
  description = "ID of the existing internet gateway"
  type        = string
}

variable "subnet_cidr" {
  description = "CIDR block for the subnet"
  type        = string
  default     = "10.0.1.0/24"
}

variable "availability_zone" {
  description = "Availability zone for the subnet"
  type        = string
  default     = "ap-southeast-3a"
}

variable "map_public_ip_on_launch" {
  description = "Whether to map public IP on launch for this subnet"
  type        = bool
  default     = false
}

variable "create_igw_route" {
  description = "Whether to create a default route to the internet gateway. Set false for private subnets"
  type        = bool
  default     = false
}