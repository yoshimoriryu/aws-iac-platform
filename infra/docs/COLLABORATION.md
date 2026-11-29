# Procal — Team Collaboration Guideline

**Team g1** (Group 1, Challenge 3). Source of truth for how the three of us build, review, version, and ship the five Procal repos. Each service repo links here from its own `CONTRIBUTING.md`; edit this file, not the copies.

## 1. Team & ownership

Three people, split **by environment** (not by service):

| Owner | Environment |
|---|---|
| (dev owner) | **dev** |
| **you** | **staging** |
| (prod owner) | **prod** |

- **Code is collectively owned.** Anyone may open a PR against any repo. No `CODEOWNERS`.
- **Environment ownership = learning + operations**, *not* a merge gate. Each owner is responsible for **their env's config, resources, health, and is first-responder/on-call for that env**.
- Repos: `dora` (FastAPI backend), `maps` (Next.js frontend+BFF), `boots` (Go email worker), `diego` (SwiftUI iOS app), `procal-infra-1` (shared infra). See [`ARCHITECTURE.md`](./ARCHITECTURE.md).

## 2. Branching & promotion

- **Trunk-based.** One long-lived branch per repo: `main`. No `dev`/`staging`/`prod` branches.
- **Fully-automated CD.** A merge to `main` flows automatically **dev → staging → prod**, gated only by tests + post-deploy smoke checks (see section 6). There is no human deploy gate — the PR review **is** the gate.
- **`main` is protected** (all repos):
  - PR-only — **no direct pushes**, including for env owners.
  - **1 approval required, from someone other than the author.** No self-approval.
  - **Green CI required** to merge (section 7).
  - Any of the three may merge once those pass.

> Because a merge auto-ships to prod, the PR is the only human checkpoint before production. Treat it accordingly.

## 3. Naming & commit conventions

**Branches:** `<type>/<card#>-<slug>` — lowercase, kebab-case. `type ∈ {feat, fix, chore, docs, refactor, test}`. `<card#>` = the Trello card number (single board). Example: `feat/42-otp-resend`, `fix/17-logout-verb`.

**Commits:** [Conventional Commits](https://www.conventionalcommits.org) — `type(scope): subject`.

- Subject ≤ 50 chars, imperative mood.
- `scope` optional; when used it's the **sub-module**, not the service (the repo already names the service): `feat(estimates): …`, `fix(consumer): …`.
- Keep the Trello link **out of the subject** (svu reads the subject). Put it in a **footer**:

```
fix(auth): reject logout on GET

Trello: https://trello.com/c/aBcD1234
```

**PR title:** same Conventional-Commits format (so squash-merge yields a clean history line). **PR description** pastes the full Trello card URL.

**Trello:** single board. Enable the **Bitbucket Cloud Power-Up** so cards auto-show branch / PR / build status.

## 4. Versioning & releases

- **Semantic versioning via [`svu`](https://github.com/caarlos0/svu)** — language-agnostic (reads git tags + Conventional Commits only; not Go-specific).
- `feat:` → minor, `fix:` → patch, `!` / `BREAKING CHANGE:` → major.
- The **merge-to-`main` pipeline auto-tags** with `svu next` before deploying. No manual tagging.
- The tag is both the promoted version and the rollback marker.

## 5. Build artifacts

**Build once, promote the same artifact to all envs.** Never rebuild per env (a rebuild ≠ what staging tested). Config is injected per env at runtime (section 8), the artifact is identical.

| Repo | Artifact | Name |
|---|---|---|
| `boots` | static Go binary (arm64) | `boots-<version>` |
| `dora` | app + **venv** tarball (arm64) | `dora-<version>.tar.gz` |
| `maps` | `output: standalone` bundle tarball | `maps-<version>.tar.gz` |
| `diego` | — | TestFlight build (own versioning, see section 10) |

- `<version>` = the svu tag, bare (e.g. `1.2.0`, no `v` prefix). No arch suffix — **all hosts are `arm64`** (the single supported arch).
- **No environment in the artifact name** — same file ships everywhere.
- **Storage:** `s3://procal-g1-artifacts-<account-id>/<service>/<version>/<artifact-file>`.

## 6. Deployment

- **Target:** EC2 instances behind **one public ALB** (to start; `dora` stays private, reached via `maps`), running binaries directly under **systemd**. Driver: **AWS SSM Run Command** (no SSH key sprawl, auditable).
- **On-instance layout (flat — per the infra README):**
  - `dora` → `/opt/dora/` (`app/`, `alembic/`, `venv/`, …), unit `dora.service`
  - `maps` → `/opt/maps/` (`server.js`, `.next/`, `public/`), unit `maps.service`
  - `boots` → `/opt/boots/boots`, unit `boots.service`
- **Deploy step:** SSM pulls the artifact from S3 → unpacks into `/opt/<service>/` → `systemctl restart <service>.service`.
- **Pipeline chain (merge → `main`):** `build once → svu auto-tag → deploy dev → smoke → deploy staging → smoke → deploy prod → smoke`. Each **smoke check gates the next env** — a failure halts the chain and prod is untouched.
  - Smoke for `dora` / `maps` = HTTP `GET /health`.
  - Smoke for `boots` (no HTTP) = `systemctl is-active` + DLQ-not-growing.
- **Rollback:** re-pull the **previous version's artifact** from S3, overwrite `/opt/<service>/`, restart. (Flat layout → rollback is a re-deploy, not an instant symlink swap.) Doctrine: **roll back to stop the bleeding, then fix forward** (section 9).

## 7. Quality bar (this is the only gate before prod)

**Required CI checks to merge `main`** — all green:

1. Build
2. Unit tests
3. Integration tests
4. Lint + format
5. Contract tests (section 8)

**Lint/format per language** (CI-enforced, no style debates in review):

- `dora`: ruff + black (or ruff-format)
- `maps`: eslint + prettier (`next lint`)
- `boots`: gofmt + `go vet`
- `diego`: swiftformat / swiftlint

**Coverage:** **ratchet — must not decrease**, with a floor of **60%**. No arbitrary high target.

**Definition of Done (PR checklist):**

- [ ] Tests added/updated for the change
- [ ] Conventional-commit title + Trello card linked
- [ ] Docs updated if behavior changed (`ARCHITECTURE.md`)
- [ ] Backward-compatible (expand/contract) — or migration/coordination plan noted
- [ ] DB change ships an **Alembic migration** (never runtime `create_all` in staging/prod)
- [ ] Ran locally / smoke-checked

## 8. Cross-service compatibility

Five services deploy independently and automatically. **Every change ships in a backward-compatible step; breaking changes span multiple deploys (expand/contract / parallel-change).** Three seams:

### a) `dora` HTTP API

Consumed by `maps` + `diego` via `/api/v1`.

- Additive changes only to `v1`; never remove/rename a field in place.
- Breaking change = add new → migrate consumers → remove old, over ≥ 2 deploys. A true break = `/api/v2`.

### b) SQS message contract

`dora` produces → `boots` consumes. Flat JSON, `type` discriminator, snake_case:

| type | fields |
|---|---|
| `login_code` | `to`, `name`, `code` |
| `approval_request` | `to`, `pm_name`, `project_name`, `maps_url` |
| `approval_decision` | `to`, `project_name`, `decision`, `comment`, `estimate_id`, `maps_url` |

- **Adding a field is safe** (boots ignores unknown JSON keys) → producer-first OK.
- **A new `type` is consumer-first** — boots must learn it before dora emits it, or messages go to the DLQ.
- **Renaming/removing a field is breaking** — don't; expand/contract instead.
- `decision` must be the literal string `"approved"` — boots treats **anything else as rejected**.

### c) `dora` DB schema

- **Alembic for real** — kill runtime `create_all` in staging/prod (it is a time-bomb under auto-CD).
- Migrations are expand/contract too (add nullable → backfill → enforce; never drop-in-one-step).
- Migrations run as a **pipeline step before app start**, gated per env.

**Contract tests** in CI assert the API response shapes + the SQS schema above, so a contract break fails the PR instead of prod.

**Coordinating a breaking change:** announce before merging, tag the affected env owners, and walk the expand/contract steps together across deploys.

## 9. Hotfixes & incidents

- **No hotfix branches.** Fix forward through the normal flow: `fix/<card#>-<slug>` → PR → review → green CI → auto-promotes.
- **Roll back first, fix forward second.** If the fix isn't obvious in minutes, trigger the rollback (section 6) to stop the bleeding, then fix calmly.
- **Break-glass:** when prod is down and **no reviewer is available within ~15 min**, the on-call may **self-merge a `fix/` PR**. It must be **reviewed retroactively** next working session and noted in the incident log. This is the *only* exception to the 1-review rule, and it does **not** apply to `procal-infra-1` (section 11).

## 10. diego (iOS) — exception to most of the above

iOS does not fit the EC2/systemd/auto-CD model:

- **Distribution:** TestFlight only (internal testers); no App Store in this phase.
- **"Environment" = which API base URL is baked per build scheme/config** (dev/staging/prod), all pointed at `dora` via the `maps` `/api/v1` proxy.
- **Versioning:** `CFBundleShortVersionString` + build number, not svu.
- **Pipeline:** build → upload to TestFlight (Xcode Cloud or fastlane). Set the real `DEVELOPMENT_TEAM` in `project.yml` (currently placeholder) before release; `project.yml` is the source of truth — run `xcodegen generate` after editing it.
- Branch/commit conventions (section 3) and the PR/review gate (section 2) **still apply**.

## 11. Infrastructure repo (`procal-infra-1`) — stricter than the apps

`terraform apply` can destroy stateful resources (e.g. RDS), so infra does **not** get full-auto-to-prod:

- **`terraform plan` runs on every PR** — the plan is the review artifact.
- **Mandatory review** — no self-merge, **no break-glass** (too destructive).
- **`apply` is a manual gate for staging + prod** (dev may auto-apply).
- **Remote state + locking** — S3 backend + DynamoDB lock — so no two `apply`s collide.
- All infra is **Terraform**, parameterized by `env`; each env owner runs the same module for their env (same shape, no drift).

## 12. Environments, config & tagging

- **Isolation: single mentor-managed default VPC**, with **per-env subnets** (dev / staging / prod) — env lives **in the resource name** (`procal-g1-<env>-…`), not in a separate account. NAT is shared across the cohort (we don't create one). SGs + tags + discipline are the isolation between envs. Full network detail in `PLAN.md section 4`.
- **Config delivery (12-factor, no `.env` on disk):**
  - **Secrets** (JWT signing key, DB password — `dora` only; `boots` needs none) → **AWS Secrets Manager** (`procal/g1/<env>/<svc>`), fetched at process startup via the instance's **IAM instance profile**.
  - **Non-secret config** → **SSM Parameter Store** (`/procal/g1/<env>/*`).
- **Email egress:** **Amazon SES API** (Route53 DKIM), authenticated via the instance's IAM
  role — no SMTP, no secret — consumed only by `boots`.
- **Observability:** self-hosted **Grafana + Prometheus + Loki** (no CloudWatch). Each env owner wires alerts for their env via this stack.

**Mandatory resource tags** (cost tracking), applied via Terraform `default_tags`:

| Tag | Value | Source |
|---|---|---|
| `Owner` | `Ch3-Group1` | **cohort-mandated** (`<Ch-X>-<GroupX>`) — every resource, all groups |
| `Project` | `procal` | team |
| `Team` | `g1` | team |
| `Environment` | `dev` \| `staging` \| `prod` \| `shared` | team |
| `Service` | `maps` \| `dora` \| `boots` \| `shared` | team |
| `Tier` | `public` \| `private` \| `tooling` | team |
| `ManagedBy` | `terraform` | team |
| `Maintainer` | `<name / email>` | team (optional) |

> **Activate both `Owner` (cohort) and `Team` (ours) as Cost Allocation Tags** in the Billing console (Billing → Cost Allocation Tags) — tags don't appear in Cost Explorer until activated, and it takes ~24h to populate.
>
> Naming convention for resources: `procal-g1-<env>-<service>-<resource>` (kebab-case); secrets use `/`: `procal/g1/<env>/<service>`. See `PLAN.md section 3` for the full reference.

## 13. Working cadence

- **Async daily check-in** — Trello board + a chat thread: shipped / blocked.
- **Weekly 30-min sync** — review the `Owner=Ch3-Group1` / `Team=g1` Cost Explorer view, incidents, and any drift between envs.
- **Monitoring:** each env owner wires basic alerts for their env — ALB 5xx, `/health` down, `boots` SQS/DLQ depth. Prod owner's alerts are the loud ones.
- **Cross-service breaking change** → announce in chat before merging (section 8).
