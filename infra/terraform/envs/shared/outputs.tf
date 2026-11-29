output "tooling_subnet_id" {
  description = "ID of the private tooling subnet"
  value       = module.tooling_subnet.subnet_id
}

output "monitoring_instance_id" {
  description = "Monitoring (Grafana) instance id — for ssm start-session"
  value       = module.monitoring.instance_id
}

output "sonarqube_instance_id" {
  description = "Sonarqube instance id — for ssm start-session"
  value       = module.sonarqube.instance_id
}

output "runner_instance_id" {
  description = "Runner instance id — for ssm start-session"
  value       = module.runner.instance_id
}

output "ai_instance_id" {
  description = "Shared AI instance id — for ssm start-session"
  value       = module.ai.instance_id
}

output "tooling_instance_profiles" {
  description = "Instance profile names per box"
  value = {
    monitoring = module.monitoring_role.instance_profile_name
    sonarqube  = module.sonarqube_role.instance_profile_name
    runner     = module.runner_role.instance_profile_name
    ai         = module.ai_role.instance_profile_name
  }
}

output "runner_token_secret_name" {
  description = "Secrets Manager name for the runner registration token"
  value       = aws_secretsmanager_secret.runner_token.name
}

output "sonarqube_secret_name" {
  description = "Secrets Manager name for the sonarqube credentials (seeded by the box at first boot)"
  value       = aws_secretsmanager_secret.sonarqube.name
}

output "sonarqube_fqdn" {
  description = "DNS name of the SonarQube UI (alias to the internal tooling ALB — VPN/in-VPC only, HTTPS)"
  value       = aws_route53_record.sonarqube.fqdn
}

output "monitoring_fqdn" {
  description = "DNS name of the monitoring box (private IP — VPN/in-VPC only; telemetry ingest, NOT behind the ALB)"
  value       = aws_route53_record.monitoring.fqdn
}

output "ai_fqdn" {
  description = "DNS name of the shared AI box (private IP — VPN/in-VPC only, HTTP on :80)"
  value       = aws_route53_record.ai.fqdn
}

output "grafana_fqdn" {
  description = "DNS name of the Grafana UI (alias to the internal tooling ALB — VPN/in-VPC only, HTTPS)"
  value       = module.grafana_dns.record_fqdn
}

output "tooling_alb_dns_name" {
  description = "DNS name of the internal shared-tooling ALB (sonar + grafana)"
  value       = module.tooling_alb.alb_dns_name
}
