# Atlantis on GitLab — Migration Notes & Ops Runbook

Migrated from Bitbucket Cloud on **2026-07-10** (MR !72, apply-path drill MR !73).
Server: `https://atlantis.procal-g1.example.com` — EC2 (AL2023 arm64, t4g.small)
behind an ALB, deployed from `bootstrap/atlantis` and **applied locally, never via
Atlantis itself** (it can't manage its own runway).

## How it works now

- **Repo**: `gitlab.example.com/example-group/procal-infra-1` (allowlist pins exactly this repo).
- **Webhook**: managed as IaC (`bootstrap/atlantis/gitlab-webhook.tf`,
  `gitlab_project_hook`) → `/events`, MR + note + push events. Webhook secret is a
  Terraform-generated `random_password`; read it with
  `terraform output -raw atlantis_webhook_secret`.
- **Credentials**: Secrets Manager `procal/g1/shared/atlantis-gitlab`, JSON
  `{ "gitlab_user", "gitlab_token", "webhook_secret" }`. Injected out-of-band
  (never in git); cloud-init polls it for ~10 min at first boot.
- **Flow per MR**: autoplan on changed project dirs → conftest policy check
  (`procal-baseline`, baked server-side at `/etc/atlantis-policies`) → MR approval →
  comment `atlantis apply` → merge. `apply_requirements: [approved, mergeable, undiverged]`.
- **CI** (`.gitlab-ci.yml`, separate from Atlantis): validate/tflint/trivy/infracost on
  MRs, validate on main, manual deploy/destroy jobs (play-button only).

## Token

gitlab.com **Free tier has no group/project access tokens**, so Atlantis uses a
a **personal access token** with `api` scope.
Atlantis dies silently when it expires. To rotate (also works for switching to a
bot account, which is the better long-term fix):

1. New PAT: GitLab → avatar → Edit profile → Access tokens → Generate (legacy) token,
   scope `api`.
2. `aws secretsmanager put-secret-value --region ap-southeast-3 \
     --secret-id procal/g1/shared/atlantis-gitlab \
     --secret-string '{"gitlab_user":"<username>","gitlab_token":"<new PAT>","webhook_secret":"<terraform output -raw atlantis_webhook_secret>"}'`
3. Cloud-init only reads the secret at first boot, so replace the instance:
   `terraform apply -replace=module.atlantis.aws_instance.atlantis` in `bootstrap/atlantis`.

## Known landmines

- **`learner-atlantis-role` instance-profile wrapper gets deleted out-of-band**
  (lab admins; twice so far). Symptom: instance replacement fails with
  "Invalid IAM Instance Profile name". Fix: re-apply `bootstrap/atlantis`
  (it owns the wrapper, `iam.tf`). The ROLE itself is lab-managed and boundary-free —
  do NOT replace it with a learner-created role: those are forced under
  `LearnerRoleBoundary-Ch1`, which lacks `iam`/`route53`/`elasticloadbalancing`
  and 403s the dev-shared/ALB plans.
- **Applying `bootstrap/atlantis` needs `GITLAB_TOKEN` in the env** (gitlab provider
  for the webhook). Any `api`-scoped PAT of a project member works. glab's stored
  session token does NOT work.
- **Self-approval passes the `approved` gate** (verified in MR !73): the Atlantis
  token belongs to a member, and author approval isn't blocked. When protecting
  `main`, also enable Settings → Merge requests → "Prevent approvals by author".
- GitLab.com webhook egress CIDRs are pinned in the module
  (`34.74.90.64/28`, `34.74.226.0/24`). If webhooks stop arriving, check the
  current list in GitLab docs ("GitLab.com IP range") and update
  `gitlab_webhook_cidrs`.

## Deliberately left in place (Bitbucket era)

Nothing was torn down: secret `procal/g1/shared/atlantis-bitbucket`, the
Atlassian-IP ALB ingress rule, and the old Bitbucket pipeline definition all remain. The old
Bitbucket repo's webhook still fires at the ALB — harmless (secret mismatch),
disable it on the Bitbucket side when convenient.

## Open items for the next owner

- [ ] Protect `main` (no direct pushes) + "Prevent approvals by author"
- [ ] CI variables for manual deploy/destroy jobs: `AWS_ACCESS_KEY_ID`,
      `AWS_SECRET_ACCESS_KEY`, `AWS_DEFAULT_REGION` (masked). `INFRACOST_API_KEY`
      is already set.
- [ ] Consider a dedicated bot GitLab account for the Atlantis token
      (removes the person-dependency and the self-approval quirk)
- [ ] Remove the drill comment line at the bottom of
      `terraform/envs/dev/shared/versions.tf` with the next real MR
- [ ] Renew the PAT before it expires (see Token section)
