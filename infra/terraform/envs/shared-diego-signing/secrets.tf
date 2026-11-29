# Container only — the value (App Store Connect API key .p8 + match
# passphrase, one JSON) is seeded out-of-band so it never lands in state or
# git; same model as the envs/shared runner_token secret.

resource "aws_secretsmanager_secret" "diego_ci" {
  name        = "procal/${var.group_name}/${var.environment}/diego-ci"
  description = "Diego iOS CI secrets (App Store Connect API key + match passphrase, JSON); value seeded out-of-band"
  tags        = local.common_tags
}
