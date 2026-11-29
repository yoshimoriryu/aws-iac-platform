variable "group" { default = "g1" }
variable "owner" { default = "Ch3-Group1" }
variable "region" { default = "ap-southeast-3" }

# The single VPC shared by every environment. This is the ONE place the id lives;
# all envs read it from this layer's remote state instead of hardcoding it.
variable "vpc_id" {
  description = "ID of the shared VPC"
  type        = string
}

variable "public_subnet_cidr_3a" {
  description = "CIDR for public subnet in AZ a (internet-facing ALBs)"
  type        = string
}

variable "public_subnet_cidr_3b" {
  description = "CIDR for public subnet in AZ b (internet-facing ALBs + NAT)"
  type        = string
}

variable "alb_private_subnet_cidr_3a" {
  description = "CIDR for private subnet in AZ a (shared internal ALBs)"
  type        = string
}

variable "alb_private_subnet_cidr_3b" {
  description = "CIDR for private subnet in AZ b (shared internal ALBs)"
  type        = string
}
