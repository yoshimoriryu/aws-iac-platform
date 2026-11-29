# Shared tooling (`terraform/envs/shared`)

Group-level, cross-env DevOps tooling. Three standalone **private** EC2 boxes,
GitOps-managed by Atlantis (project `shared`, applies before app stacks):

| Box | Type | Purpose | UI port |
|-----|------|---------|---------|
| `procal-g1-shared-monitoring` | t4g.medium (+30G data) | Grafana / Prometheus / Loki | 3000 |
| `procal-g1-shared-sonarqube`  | t4g.medium             | Self-hosted code quality | 9000 |
| `procal-g1-shared-runner`     | t4g.small              | Self-hosted Bitbucket runner | — |

No public IP, no inbound. Access is via **SSM Session Manager** only. Egress
goes through the group-owned tooling NAT (`network.tf`). Roles carry
`LearnerRoleBoundary-Ch1`.

> Software provisioning (installing Grafana/Sonar/runner) is **out of scope** of
> this stack — handled by CaC. This stack is infra only.

## AMI pinning (per box — no more floating AMI)

Each box gets its AMI independently; switching a box's AMI source replaces
that box once (deliberate — the boxes are cattle):

- **sonarqube** — golden AMI baked by the config repo (`custom: build-sonarqube`
  pipeline), consumed from SSM param `/procal/g1/ami/sonarqube` (same pattern as
  dora). First boot self-seeds `procal/g1/shared/sonarqube` (admin_password +
  ci_token) via baked oneshots — no manual seeding.
- **monitoring / runner** — pinned via `monitoring_ami_id` / `runner_ami_id`
  in `terraform.tfvars`. While empty they fall back to the floating
  latest-al2023 lookup, which replaces the box whenever AWS publishes a new
  AL2023 — fill the pins with the running boxes' current `ImageId`.

## SonarQube specifics

- **No data volume**: on-box Postgres lives on the root volume;
  factory-reset on box replacement is accepted.
- **Credentials secret**: `procal/g1/shared/sonarqube` is a container only —
  the box seeds it at first boot (admin_password + ci_token JSON); the value
  never touches Terraform state or git.
- **DNS**: `sonar.shared.procal-g1.example.com` (A, TTL 300) points at
  the box's private IP — resolves publicly, routes privately (VPN/in-VPC
  only). Box replacement updates the record in the same apply.

## Cost-saving schedule (auto stop/start)

EventBridge Scheduler stops/starts all three boxes on a cron (see
`schedule.tf`). **Stopped instances bill $0 compute; EBS volumes persist**, so
Grafana data (data volume) and Sonar data (root volume) survive a stop/start.

- **Start:** 08:00 Mon–Fri (Asia/Jakarta)
- **Stop:** 20:00 Mon–Fri (Asia/Jakarta)
- => boxes are **down nights + all weekend** (Fri 20:00 → Mon 08:00).

Crons/timezone are vars (`start_schedule`, `stop_schedule`,
`schedule_timezone`). Disable entirely with `enable_scheduler = false`.

## Spinning the boxes up during "down" time

Need them outside the scheduled window? Start them manually — the scheduler
only acts at cron times, so a manual start stays up until the next scheduled
**stop** (Mon–Fri 20:00). A start on the weekend stays up until Mon 20:00.

> Run `aws sso login` first. All commands filter on `Owner=Ch3-Group1` so you
> never touch another team's instances.

**Start all our boxes:**

```bash
aws ec2 start-instances --region ap-southeast-3 --instance-ids $(
  aws ec2 describe-instances --region ap-southeast-3 \
    --filters "Name=tag:Owner,Values=Ch3-Group1" \
              "Name=tag:Environment,Values=shared" \
              "Name=instance-state-name,Values=stopped" \
    --query 'Reservations[].Instances[].InstanceId' --output text)
```

**Check state:**

```bash
aws ec2 describe-instances --region ap-southeast-3 \
  --filters "Name=tag:Owner,Values=Ch3-Group1" "Name=tag:Environment,Values=shared" \
  --query 'Reservations[].Instances[].[Tags[?Key==`Name`]|[0].Value,State.Name]' \
  --output table
```

**Stop them again when done** (same as start, swap verb + state):

```bash
aws ec2 stop-instances --region ap-southeast-3 --instance-ids $(
  aws ec2 describe-instances --region ap-southeast-3 \
    --filters "Name=tag:Owner,Values=Ch3-Group1" \
              "Name=tag:Environment,Values=shared" \
              "Name=instance-state-name,Values=running" \
    --query 'Reservations[].Instances[].InstanceId' --output text)
```

By exact IDs instead (from Terraform outputs):

```bash
terraform output                       # *_instance_id
aws ec2 start-instances --region ap-southeast-3 --instance-ids i-aaa i-bbb i-ccc
```

## Reaching a box (after it's `running`)

```bash
# shell
aws ssm start-session --region ap-southeast-3 --target <instance-id>

# port-forward a UI to localhost (Grafana example)
aws ssm start-session --region ap-southeast-3 --target <monitoring-id> \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["3000"],"localPortNumber":["3000"]}'
# Sonarqube: portNumber 9000
```

## Runner ⇄ Bitbucket wiring (automated)

We only have **repo admin** on the shared workspace (no workspace admin), so
runners are **repo-scoped** — one registered runner per app repo, all running
as containers on this ONE box (systemd template unit `bb-runner@<repo>`).
Every repo's pipeline uses the same `runs-on: [self.hosted, linux.arm64]`.

Preflight first (no changes), then wire:

```bash
../../../scripts/wire-runner.sh --check          # verify repo-admin + runners API
../../../scripts/wire-runner.sh --check-create   # + create/delete canary runner
../../../scripts/wire-runner.sh                  # wire; --recreate to replace
REPOS="dora-learner-1" ../../../scripts/wire-runner.sh   # subset
```

The script creates the runners via the Bitbucket API, writes all creds to
`procal/g1/shared/runner-token` as `{"runners": {"<repo>": {...}}}`, and
re-registers the box in place via SSM (no box replacement).

**The one manual step (do NOT forget):** the script authenticates with a
Bitbucket API credential created by hand once — its user must be **admin on
each target repo** — seeded into the secret
**`procal/g1/shared/bitbucket-api-token`**
(value: `user:app_password` or a bare access token):

```bash
aws secretsmanager put-secret-value --region ap-southeast-3 \
  --secret-id procal/g1/shared/bitbucket-api-token --secret-string '<user>:<app_password>'
```

If that token is lost/rotated in Bitbucket, re-seed the secret — everything
else stays hands-off. The runners endpoint is Atlassian's *internal* API; if
it ever breaks, fall back to the manual UI flow in
`PROVISION-FROM-ZERO.md` Phase 4.

The box's registration logic lives in `/usr/local/bin/bb-runner-register`
(written by `templates/runner-user-data.sh.tftpl`) — secret rotation only
needs that re-run (the wire script does it via SSM), not a box replacement.
Runners removed from the secret get their `bb-runner@` units stopped on the
next re-register.

> **Sizing:** each runner container idles at a few hundred MB. Three of them
> on the t4g.small is tight once a real build runs — bump
> `runner_instance_type` to `t4g.medium` (boundary caps at medium) if builds
> start OOMing.

## Notes

- Manual start/stop does **not** drift Terraform — instance run-state isn't
  managed by TF.
- A CI job running on the runner at 20:00 gets killed (all 3 are scheduled).
  If that becomes a problem, move the runner to a weekend-only schedule.
- Runner registration token: secret `procal/g1/shared/runner-token` is a
  **container only** — `scripts/wire-runner.sh` sets its value (never commit it).
