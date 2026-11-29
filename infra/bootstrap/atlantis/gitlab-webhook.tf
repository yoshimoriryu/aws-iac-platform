# GitLab project webhook → Atlantis, managed as IaC (no manual clicking).
# Auth: the gitlab provider reads GITLAB_TOKEN from the environment — export a
# token with `api` scope on procal-g1 before plan/apply (this stack is applied
# locally, like the rest of bootstrap/atlantis).
#
# The webhook secret is generated here (single source of truth); the SAME value
# must land in the atlantis-gitlab Secrets Manager secret's `webhook_secret`
# key (injected out-of-band, see atlantis-secrets.tf):
#   terraform output -raw atlantis_webhook_secret

variable "gitlab_project_path" { default = "procal-g1/procal-infra-1" }

data "gitlab_project" "infra" {
  path_with_namespace = var.gitlab_project_path
}

resource "random_password" "atlantis_webhook_secret" {
  length  = 40
  special = false
}

resource "gitlab_project_hook" "atlantis" {
  project = data.gitlab_project.infra.id
  url     = "https://${var.atlantis_domain_name}/events"
  token   = random_password.atlantis_webhook_secret.result

  # Atlantis needs MR open/update/close, comment commands, and push updates.
  merge_requests_events   = true
  note_events             = true
  push_events             = true
  enable_ssl_verification = true
}

output "atlantis_webhook_secret" {
  value     = random_password.atlantis_webhook_secret.result
  sensitive = true
}
