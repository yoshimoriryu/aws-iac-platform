output "vpn_instance_id" {
  description = "ID of the VPN/bastion instance"
  value       = module.vpn.instance_id
}

output "vpn_public_ip" {
  description = "Elastic IP of the VPN endpoint"
  value       = aws_eip.vpn.public_ip
}

output "vpn_security_group_id" {
  description = "Security group ID of the VPN instance"
  value       = module.vpn_security_group.security_group_id
}
