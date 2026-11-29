# Procal Infra — Implementation Plan (Group g1)

> **SUPERSEDED — historical design notes.** Parts of this plan were never
> built as written: the DynamoDB state lock and the default-VPC layout do not
> exist. The live system uses the S3 backend's native lockfile
> (`use_lockfile = true`) and a custom VPC (`10.1.0.0/20`). See
> `docs/PROVISION-FROM-ZERO.md` for the current runbook.

**Status:** DRAFT — for team review.
**Scope owner:** staging env owner (you), with dev + prod owners reviewing.
**Board:** [Challenge-3 Trello](https://trello.com/invite/b/6a263bb4cf73269c4d2a8945/ATTI833b6a159cf068f35812862b5553b845AC00E6C5/challenge-3-board)

This plan stands up the shared AWS infrastructure in `procal-infra-1` that the four service repos deploy onto, and produces the two near-term deliverables: an **AWS infra diagram** and a **cost estimate**. It follows the team **Conventions & Guidelines** (single source of truth).

---

## 1. Objectives

1. A reviewed **network + resource design** following the naming/CIDR conventions.
2. **AWS infra diagram** (architecture + network topology).
3. **First cost estimate** (rough, then Terraform-accurate).
4. A path to Terraform-provision it per `COLLABORATION.md §11` (plan-on-PR, manual apply for stg/prd, remote state + lock).

---

## 2. Naming reference

Pattern: `procal-<group>-<env>-<service>-<resource>` — all **kebab-case**, lowercase, no spaces/underscores/capitals.
`group = g1` · `env ∈ {dev, stg, prd}` · `service ∈ {maps, dora, boots, shared}`.

| Resource | Example |
|---|---|
| VPC | `procal-g1-dev-vpc` |
| Subnet | `procal-g1-dev-public-1a`, `procal-g1-dev-private-1a` |
| Security Group | `procal-g1-dev-maps-sg`, `procal-g1-dev-rds-sg` |
| EC2 | `procal-g1-prd-maps-1`, `procal-g1-prd-dora-2` |
| ALB | `procal-g1-prd-public-alb`, `procal-g1-prd-internal-alb` |
| RDS | `procal-g1-prd-rds` |
| SQS | `procal-g1-prd-email-queue`, `procal-g1-prd-email-dlq` |
| Secret (uses `/`) | `procal/g1/prd/dora`, `procal/g1/prd/boots` |
| IAM role | `procal-g1-prd-dora-role` |
| S3 artifacts | `procal-g1-artifacts-<account-id>` |

Artifacts: `maps-1.2.0.tar.gz` (Next.js standalone) · `dora-1.2.0.tar.gz` (venv) · `boots-1.2.0` (Go binary).

> **Arch: all hosts are `arm64` (Graviton).** No arch in the artifact name. Implications: EC2 = Graviton (`t4g.*`); `boots` compiled `GOARCH=arm64`; `dora` venv built on arm64 (asyncpg native wheel must be arm64); CI build runners target arm64.

---

## 3. Tagging

Applied via Terraform **`default_tags`**. `Owner` + `Project` + `Team` + `ManagedBy` are constant; `Environment` / `Service` / `Tier` / `Maintainer` overridden per resource.

| Key | Value | Source |
|---|---|---|
| `Owner` | `Ch3-Group1` | **cohort-mandated** (`<Ch-X>-<GroupX>`, every resource, all groups) |
| `Project` | `procal` | team |
| `Team` | `g1` | team |
| `Environment` | `dev` \| `stg` \| `prd` \| `shared` | team |
| `Service` | `maps` \| `dora` \| `boots` \| `shared` | team |
| `Tier` | `public` \| `private` \| `tooling` | team |
| `ManagedBy` | `terraform` | team |
| `Maintainer` | `<name / email>` | team (optional) |

> **`Owner` (cohort) and `Team` (ours) are both cost-allocation keys** — activate both in Billing → Cost Allocation Tags (~24h to populate).

---

## 4. Network topology

**Mentor-managed default VPC, `172.31.0.0/16`.** We do **not** create or manage the VPC, IGW, or main route tables — they belong to the mentors. We reference the VPC via a Terraform **data source** and create our own subnets inside it.

Region **`ap-southeast-3`** (Jakarta), AZs **`3a` / `3b`**. NAT already exists and is **shared across the 10 cohort groups** — we do **not** create one, just route private subnets to it.

**Private subnets:**

| Env / AZ | CIDR | Range |
|---|---|---|
| Dev 3a | `172.31.191.0/27` | `.0–.31` |
| Dev 3b | `172.31.191.32/27` | `.32–.63` |
| Staging 3a | `172.31.191.64/27` | `.64–.95` |
| Staging 3b | `172.31.191.96/27` | `.96–.127` |
| Prod 3a | `172.31.191.128/26` | `.128–.191` |
| Prod 3b | `172.31.191.192/26` | `.192–.255` |
| Tooling 3a | `172.31.161.32/27` | `.32–.63` |

**Public subnets:**

| AZ | CIDR | Range |
|---|---|---|
| Public 3a | `172.31.161.0/28` | `.0–.15` |
| Public 3b | `172.31.161.16/28` | `.16–.31` |

**Design notes:**
- `172.31.191.0/24` tiles cleanly: Dev `.0–.63`, Staging `.64–.127`, Prod `.128–.255`. No overlap.
- `172.31.161.x`: Public `.0–.31`, Tooling `.32–.63`. No overlap.
- All envs are multi-AZ at the subnet level (3a + 3b). Prod gets `/26` per AZ; dev/stg `/27`. Note: 2-AZ *subnets* ≠ paying for multi-AZ RDS — keep RDS single-AZ for dev/stg (§5); the second AZ just lets the ALB span two AZs and allows prod HA.

> **Before first `apply`:** confirm these CIDRs don't collide with subnets the default VPC already has. Since we create our own subnets, we own avoiding the collision.

---

## 5. Sizing & cost strategy

- **EC2:** one per service per env (§11), `t4g.small` for maps/dora, `t4g.micro` for boots — uniform across envs (bump prd later if load needs it). **Schedule dev + stg off nights/weekends** for the biggest saving.
- **RDS:** single-AZ for dev/stg, **multi-AZ for prd only** (~2× — don't pay it on non-prod). One instance per env (`procal-g1-<env>-rds`).
- **NAT:** already exists, shared across the 10 cohort groups — **do not create one**; route private subnets at it. Optional **VPC endpoints** (S3/SQS/Secrets/SSM) cut data charged through the shared NAT.
- **ALB:** **start with ONE** public ALB and expand later if needed. Keep `dora` private (reached via `maps` over a private target/IP), not exposed.
- **Observability:** self-hosted (Grafana/Prometheus/Loki) — see §8/§11. No CloudWatch.
- **Watch:** inter-AZ data transfer, monitoring disk/retention.

---

## 6. Build phases (ordered)

1. **Bootstrap** — TF remote state bucket + DynamoDB lock (chicken-egg: create before TF backend).
2. **Network** — reference the mentor-managed default VPC via TF `data` source (do **not** create). Create our subnets per §4; base SGs; route private subnets to the **pre-existing shared NAT**; optional VPC endpoints.
3. **Identity** — per-service IAM roles/instance profiles (`procal-g1-<env>-<svc>-role`), least privilege: dora → SQS publish + secrets read; boots → SQS recv/delete + secrets + SES send; all → S3 artifacts read.
4. **Data/messaging** — RDS (Postgres), SQS queue + DLQ, S3 artifact bucket.
5. **Secrets/config** — Secrets Manager entries (`procal/g1/<env>/<svc>`), SSM Parameter Store for non-secret config.
6. **Compute** — EC2 + systemd units (`dora.service` etc.), SSM Run Command deploy path.
7. **Edge** — one ALB to start (§5), Route53 records, ACM cert.
8. **Email** — **SES**: verify domain + DKIM (Route53), **request production access (exit sandbox)**.
9. **Observability** — monitoring instance: Grafana + Prometheus + Loki + Alertmanager; exporters on hosts.
10. **Guardrails** — AWS Budgets + alerts per env, tag enforcement.
11. **Outputs** — infra diagram (§7) + Infracost estimate (§8).

Each phase ships via the infra PR flow: `terraform plan` on PR → review → manual `apply` (dev auto, stg/prd gated).

---

## 7. Deliverable A — AWS infra diagram

- **Two views:** (1) logical service architecture (already in `ARCHITECTURE.md`), (2) **network/deployment** diagram — VPC, subnets, AZs, ALB, EC2, RDS, SQS, SES, NAT, endpoints, IAM boundaries.
- **Tool:** **`diagrams` Python lib** (code → PNG, version-controlled, renders as a plain image). draw.io as fallback if hand-drawing is preferred.
- Commit the source + rendered PNG to `procal-infra-1`.

---

## 8. Deliverable B — Cost estimate

- **First pass (below):** hand estimate to sanity-check the budget.
- **Ongoing (once TF exists):** **Infracost** in the infra pipeline → a **cost diff on every infra PR**. Fits the `Team=g1` cost goal + the plan-on-PR flow.
- Report cost **per env** + shared (mirrors the cost-allocation tags).

### First-pass estimate

Region `ap-southeast-3`, on-demand, Linux/`arm64` (Graviton), 24/7. **Rough — ±~15%; verify with AWS Pricing Calculator / Infracost.** Free tier ignored (cohort accounts likely not eligible).

**One EC2 per service per env** (no co-location) — for learning + independent scaling later. **Observability self-hosted** (Grafana + Prometheus + Loki) — **no CloudWatch** (metrics via Prometheus, logs via Loki). 9 app instances + 3 tooling = 12 EC2.

#### EC2 (itemized)

| Instance | Env | Type | vCPU / RAM | ~$/mo |
|---|---|---|---|---|
| `procal-g1-dev-maps-1` | dev | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-dev-dora-1` | dev | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-dev-boots-1` | dev | `t4g.micro` | 2 / 1 GB | 7 |
| `procal-g1-stg-maps-1` | stg | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-stg-dora-1` | stg | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-stg-boots-1` | stg | `t4g.micro` | 2 / 1 GB | 7 |
| `procal-g1-prd-maps-1` | prd | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-prd-dora-1` | prd | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-prd-boots-1` | prd | `t4g.micro` | 2 / 1 GB | 7 |
| `procal-g1-shared-sonarqube-1` | tooling | `t4g.medium` | 2 / 4 GB | 27 |
| `procal-g1-shared-runner-1` | tooling | `t4g.small` | 2 / 2 GB | 14 |
| `procal-g1-shared-monitoring-1` | tooling | `t4g.medium` | 2 / 4 GB | 27 |
| | | | **EC2 subtotal** | **173** |

> `boots` is headless → `t4g.micro` is plenty. `maps`/`dora` on `t4g.small`. SonarQube wants RAM — `t4g.medium` (4 GB) is the floor; bump to `t4g.large` if its Elasticsearch struggles. **Monitoring** (Grafana + Prometheus + Loki) on `t4g.medium`; trim to `small` if metrics-only, bump if Loki retention grows.
>
> **No CloudWatch.** Metrics via **Prometheus** (`node_exporter`, `postgres_exporter`, app metrics); logs via **Loki**; dashboards + alerting via **Grafana + Alertmanager**. ALB-level signals (e.g. LB 5xx) are derived from app metrics + ALB access logs shipped to Loki.

#### Everything else

| Item | Config | ~$/mo |
|---|---|---|
| EBS | 9× 8 GB + sonarqube 15 + runner 15 + monitoring 20 (gp3, 122 GB) | 12 |
| RDS dev | `db.t4g.micro`, single-AZ | 13 |
| RDS stg | `db.t4g.micro`, single-AZ | 13 |
| RDS prd | `db.t4g.small`, **multi-AZ** | 52 |
| RDS storage + backup | ~20 GB ×3 | 8 |
| ALB | 1× public + low LCU | 19 |
| **SQS** | < 1M req/mo | ~0 (free tier) |
| **SES** | low-volume plain-text email | < 1 |
| S3 + data transfer | artifacts, egress | ~4 |
| **NAT** | shared (cohort) — **not billed to us** | 0 |

#### Total

| | ~$/mo |
|---|---|
| EC2 (incl. self-hosted monitoring) | 173 |
| EBS | 12 |
| RDS | 86 |
| ALB | 19 |
| SQS + SES + S3 + transfer | ~5 |
| **Total (24/7)** | **≈ 295** |

**Cost levers:**

- Schedule **dev + stg EC2 off** nights/weekends (6 instances) → −~$49/mo. (EBS still billed while stopped.)
- **prd RDS single-AZ** (drop HA for now) → −~$26/mo.
- Both → **lean ≈ $220/mo** (~$2.6k/yr). (Monitoring runs 24/7 — not scheduled off.)

**Read:** the bill is **EC2 + RDS** (~$259 of $295). **SES and SQS are effectively free** at this volume. Self-hosting Grafana costs ~$27/mo (the monitoring instance) — bought with full control + a real observability stack to learn, and no dual-stack maintenance. Biggest lever = scheduling the 6 non-prod app instances off-hours.

---

## 9. Risks / gotchas

- **SES sandbox** blocks `boots` end-to-end until production access is granted + domain/DKIM verified — start this early (lead time). Confirm if SES is shared/mentor-managed (§10 Q3).
- **TF state bootstrap** is a chicken-egg; do it as a tiny separate step/stack.
- **Subnet CIDRs must not collide** with the shared default VPC's existing subnets — verify before first `apply`.
- **Permissions** — we may lack rights to create some resources in the shared VPC/account; raise with mentors per item (§10 Q1).
- **Single-VPC isolation** — dev can reach prd's network; SGs + tags + discipline are the only guardrails.

---

## 10. Open questions for the team

1. **What can we create vs not?** §11 is the proposed resource inventory — tell me which items we're allowed to provision (and which the mentors own: Route53 zone? ACM? SES identity? the shared NAT route table?).
2. **Default-VPC collision** — verify our subnet CIDRs are free in the shared VPC before first `apply`.
3. **SES** — is the SES identity/domain shared (mentor-managed) or per-group? Drives the sandbox-exit step.

---

## 11. Proposed resource inventory (open Q1 — mark what we may create)

All `arm64` (Graviton). Sizes are starting points to tune against the cost estimate (§8). Mark each ✅ allowed / ❌ mentor-owned / ✏️ change.

### Per environment (×3: dev, stg, prd)

| Resource | Name pattern | Proposed | Notes |
|---|---|---|---|
| EC2 — maps | `procal-g1-<env>-maps-1` | `t4g.small` | Next.js standalone under systemd |
| EC2 — dora | `procal-g1-<env>-dora-1` | `t4g.small` | uvicorn under systemd |
| EC2 — boots | `procal-g1-<env>-boots-1` | `t4g.micro` | headless worker, no inbound |
| RDS Postgres | `procal-g1-<env>-rds` | `db.t4g.micro` (dev/stg, single-AZ) · `db.t4g.small` (prd, multi-AZ) | subnet group spans 3a+3b |
| SQS queue + DLQ | `procal-g1-<env>-email-queue` / `-email-dlq` | — | redrive policy → DLQ |
| Secrets | `procal/g1/<env>/dora` | — | DB pw, JWT key (`boots` needs none — SES auth is IAM-role only) |
| SSM Parameters | `/procal/g1/<env>/*` | — | non-secret config |
| Security groups | `procal-g1-<env>-{alb,maps,dora,boots,rds}-sg` | — | see rules below |
| IAM roles | `procal-g1-<env>-{maps,dora,boots}-role` | — | least-privilege instance profiles |
| ALB target groups | `procal-g1-<env>-maps-tg` | — | on the shared ALB |

> **One EC2 per service in every env** (no co-location) — for learning + independent scaling later. Trade-off: ~$50/mo more than co-locating dev/stg (see §8). Main cost lever instead = **schedule the 6 non-prod instances off-hours**.

### Shared / once

| Resource | Name | Proposed | Notes |
|---|---|---|---|
| ALB (public) | `procal-g1-public-alb` | 1, host-based routing per env | start with one (§5); `dora` stays private |
| S3 artifacts | `procal-g1-artifacts-<account-id>` | 1 bucket | versioned by release |
| TF state | `procal-g1-tfstate-<account-id>` + `procal-g1-tflock` (DynamoDB) | 1 each | bootstrap first |
| AWS Budgets | per env + total | — | cost guardrail |

> **No CloudWatch** — single observability stack (Grafana/Prometheus/Loki, below). Avoids running two obs stacks; revisit only if a real urgency needs CloudWatch later.

### Tooling subnet (`172.31.161.32/27`)

| Resource | Name | Proposed | Notes |
|---|---|---|---|
| EC2 — SonarQube | `procal-g1-shared-sonarqube-1` | `t4g.medium` | needs ~2–4 GB RAM |
| EC2 — CI runner | `procal-g1-shared-runner-1` | `t4g.small` | self-hosted Bitbucket runner |
| EC2 — Monitoring | `procal-g1-shared-monitoring-1` | `t4g.medium` | Grafana + Prometheus + Loki + Alertmanager |

### Security-group rules (least privilege)

| SG | Inbound | Outbound |
|---|---|---|
| `alb-sg` | 80/443 from internet | to `maps-sg` (app port) |
| `maps-sg` | app port from `alb-sg` | to `dora-sg`, NAT |
| `dora-sg` | 8000 from `maps-sg` | to `rds-sg`:5432, NAT (SQS/Secrets/SSM) |
| `boots-sg` | none | NAT (SQS/SES/Secrets) |
| `rds-sg` | 5432 from `dora-sg` only | — |
| `monitoring-sg` | 3000 (Grafana UI) from team/VPN | scrape targets — `node_exporter`:9100, app metrics, `postgres_exporter`:9187 |

> Each scraped host/SG allows inbound on its exporter port **from `monitoring-sg` only**. Loki ingest: agents (promtail/alloy) on hosts push to the monitoring instance.

### Likely mentor-owned (confirm — we reference, don't create)

- Default **VPC**, IGW, main route tables, the **shared NAT** (+ whether we may edit its route table).
- **Route53** hosted zone for `example.com` (we'd only add records).
- Possibly **ACM** cert and the **SES** domain identity (shared cohort).
