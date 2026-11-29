# Bitbucket creds for Atlantis; value injected out-of-band. Expected JSON:
# { "bitbucket_user": ..., "bitbucket_token": ..., "webhook_secret": ... }
# LEGACY (pre-GitLab-migration): kept so the old secret value is preserved;
# the server no longer reads it.
resource "aws_secretsmanager_secret" "atlantis_bitbucket" {
  name = "procal/${var.group}/shared/atlantis-bitbucket"
  tags = { Name = "procal/${var.group}/shared/atlantis-bitbucket" }
}

# GitLab creds for Atlantis; value injected out-of-band. Expected JSON:
# { "gitlab_user": ..., "gitlab_token": ..., "webhook_secret": ...,
#   "gemini_api_key": ... }
# gitlab_user  = GitLab username the token belongs to
# gitlab_token = a PAT with `api` scope (group/project access tokens are
#                Premium-only on gitlab.com; this group is Free tier, so a
#                personal access token of a member is used instead)
# webhook_secret = terraform output -raw atlantis_webhook_secret (see gitlab-webhook.tf)
# gemini_api_key = key for the AI plan-summary hook (aistudio.google.com/apikey).
#                  Rides in this secret (not its own) because the instance role
#                  is the lab-managed learner-atlantis-role — we cannot attach
#                  new read grants to it. Read per-plan; absent => hook no-ops.
resource "aws_secretsmanager_secret" "atlantis_gitlab" {
  name = "procal/${var.group}/shared/atlantis-gitlab"
  tags = { Name = "procal/${var.group}/shared/atlantis-gitlab" }
}
