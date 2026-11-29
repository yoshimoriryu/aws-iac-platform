# Procal — Trunk-Based Workflow

Single `main` per repo. A merge to `main` auto-promotes dev → stg → prd, gated by tests + smoke. The PR is the only human checkpoint.

![diagram](./WORKFLOW-1.png)

**Notes**

- **Gate = PR** (1 non-author approval + green CI). No direct push to `main`.
- **Smoke** gates each hop: `dora`/`maps` = `GET /health`; `boots` = `systemctl is-active` + DLQ not growing. A failure halts the chain — prd is never reached by a bad build.
- **Versioning:** `svu` auto-tags on merge (`1.2.0`); same artifact promoted to every env.
- **Rollback:** re-deploy the previous artifact from S3. Doctrine: roll back to stop the bleeding, then fix forward.
- **Break-glass:** prd down + no reviewer in ~15 min → on-call may self-merge a `fix/`, reviewed retroactively.
- **Infra repo (`procal-infra-1`) is stricter** — not full-auto: `terraform plan` on PR, mandatory review, **manual `apply` gate for stg + prd** (no break-glass).
- **diego (iOS)** is separate — builds to TestFlight, not this EC2/auto-CD chain.
