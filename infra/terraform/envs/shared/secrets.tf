# Registration-token secret for the self-hosted Bitbucket runner. Container
# only — the token value is injected out-of-band, so it never lands in state or
# git. (The secrets_manager module requires a secret_string, which would write
# the value into state; a raw resource keeps it empty.)

resource "aws_secretsmanager_secret" "runner_token" {
  name        = "procal/${var.group_name}/${var.environment}/runner-token"
  description = "Bitbucket self-hosted runner registration token (value set out-of-band)"
  tags        = local.common_tags
}

# Bitbucket API credential used by scripts/wire-runner.sh to create runners
# programmatically (the ONE manual wiring step left: this token is created by
# hand in Bitbucket — workspace-admin scope — and seeded here out-of-band).
# Value: either "user:app_password" (Basic) or a bare workspace access token
# (Bearer). Container only, same reasoning as runner_token.
resource "aws_secretsmanager_secret" "bitbucket_api_token" {
  name        = "procal/${var.group_name}/${var.environment}/bitbucket-api-token"
  description = "Bitbucket API credential for runner wiring (wire-runner.sh); value set out-of-band"
  tags        = local.common_tags
}

# SonarQube credentials. Same container-only reasoning as runner_token: no
# secret_string here, so the value never lands in state or git — the box itself
# seeds it at first boot.
resource "aws_secretsmanager_secret" "sonarqube" {
  name        = "procal/${var.group_name}/${var.environment}/sonarqube"
  description = "SonarQube credentials (admin_password + ci_token JSON), seeded at first boot by the box itself"
  tags        = local.common_tags
}

# Grafana admin credentials. Container only (same reasoning as the sonarqube
# secret): the monitoring box seeds the value itself during provisioning.
resource "aws_secretsmanager_secret" "grafana" {
  name        = "procal/${var.group_name}/${var.environment}/grafana"
  description = "Grafana admin credentials (admin_password JSON), seeded by the monitoring box"
  tags        = local.common_tags
}
