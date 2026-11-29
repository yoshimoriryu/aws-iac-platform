# bootstrap/

Local-only foundation stacks applied by hand (not via Atlantis). Live contents:

- `main.tf` — tfstate bucket + baseline account bootstrap (applied locally).
- `atlantis/` — the Atlantis server stack (network, secrets, DNS delegation).
- `modules/atlantis/` — module + OPA policies backing `atlantis/`.

## Removed stubs (where their responsibilities went)

- `tooling/` — group-level tooling (SonarQube box, runner box, artifacts
  bucket, etc.) moved to `terraform/envs/shared`, managed by Atlantis as the
  `shared` project.
- `branch-protection/` — Bitbucket branch protection is configured manually in
  the Bitbucket repository settings (no Terraform provider in use for it).
