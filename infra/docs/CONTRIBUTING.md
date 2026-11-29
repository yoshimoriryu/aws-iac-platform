# Contributing — procal-infra-1

Full team guideline: [`COLLABORATION.md`](./COLLABORATION.md) (source of truth for all five Procal repos).

**This repo is stricter than the service repos** (Terraform can destroy state):

- `terraform plan` on every PR — the plan is the review artifact.
- **Mandatory review, no self-merge, no break-glass.**
- `apply` is a **manual gate for staging + prod** (dev may auto-apply).
- Remote state + lock (S3 + DynamoDB).

Quick reference:

- Branch: `<type>/<card#>-<slug>` (e.g. `chore/31-add-dlq-alarm`)
- Commit: Conventional Commits; Trello link in the footer.
- All resources tagged via `default_tags` — `Team=G1C3` is mandatory.

See [`COLLABORATION.md §11–12`](./COLLABORATION.md#11-infrastructure-repo-procal-infra-1--stricter-than-the-apps) for details.
