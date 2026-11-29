output "vpc_id" {
  description = "ID of the shared VPC"
  value       = var.vpc_id
}

output "internet_gateway_id" {
  description = "ID of the shared internet gateway"
  value       = data.aws_internet_gateway.shared.id
}

output "nat_gateway_id" {
  description = "ID of the single shared NAT gateway"
  value       = aws_nat_gateway.shared.id
}

output "public_subnet_ids" {
  description = "Public subnet ids (2 AZ) for internet-facing ALBs"
  value       = [module.public_3a.subnet_id, module.public_3b.subnet_id]
}

output "alb_private_subnet_ids" {
  description = "Private subnet ids (2 AZ) for shared internal ALBs"
  value       = [module.alb_private_3a.subnet_id, module.alb_private_3b.subnet_id]
}
