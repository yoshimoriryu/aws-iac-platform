output "atlantis_url" { value = module.atlantis.atlantis_url }
output "atlantis_instance_id" { value = module.atlantis.instance_id }
output "shared_zone_name_servers" { value = aws_route53_zone.shared.name_servers }
output "shared_zone_id" { value = aws_route53_zone.shared.zone_id }
output "atlantis_bitbucket_secret_name" { value = aws_secretsmanager_secret.atlantis_bitbucket.name }
