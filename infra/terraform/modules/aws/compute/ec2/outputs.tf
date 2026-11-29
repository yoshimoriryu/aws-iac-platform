output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.app_server.id
}

output "instance_arn" {
  description = "ARN of the EC2 instance"
  value       = aws_instance.app_server.arn
}

output "network_interface_id" {
  description = "Network interface ID of the instance"
  value       = aws_instance.app_server.primary_network_interface_id
}

output "private_ip" {
  description = "Private IPv4 address of the instance"
  value       = aws_instance.app_server.private_ip
}