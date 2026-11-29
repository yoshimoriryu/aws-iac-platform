# Procal — System Architecture (Helicopter View)

**Procal (Project Cost Calculator)** is an internal tool for building, submitting, and approving project cost estimates. PMs assemble estimates from a rate card (role × seniority × hours) plus additive multipliers; approvers approve/reject; admins manage users. The system is split into **four microservices** plus shared AWS infrastructure.

## Services at a glance

| Service | Stack | Role | Talks to |
|---|---|---|---|
| **dora** | Python / FastAPI + async SQLAlchemy | Backend & system of record — auth, estimates, approvals, admin; publishes email events | RDS, SQS, Secrets Manager |
| **maps** | Next.js 15 (App Router) | Web UI + BFF; proxies iOS at `/api/v1/*` | dora |
| **diego** | Swift / SwiftUI (iOS 16+) | Approver mobile app (TestFlight) | dora (via maps proxy) |
| **boots** | Go 1.22 | Headless SQS→SES email worker | SQS, SES |

## System diagram

See the table above and the sequence diagram below.

## End-to-end: submit → approve → notify

![diagram](./ARCHITECTURE-2.png)

## Cross-cutting facts

- **Auth:** email + 6-digit OTP everywhere. `dora` issues HS256 JWT (~60 min). Web carries it as an HttpOnly `dora_jwt` cookie (set by `maps`); iOS stores it in Keychain and sends `Authorization: Bearer`. `dora` accepts either.
- **Email is fully decoupled:** `dora` never sends mail — it only publishes to SQS. `boots` is the sole email egress, via the SES API (IAM-role auth, no secret). Delivery is **at-least-once** (dedupe-tolerant).
- **Money:** integer IDR; multipliers are additive floats. Estimates snapshot rates so historical totals are immutable.
- **Secrets:** `dora` pulls credentials from AWS Secrets Manager (`ap-southeast-3` / Jakarta) at startup; `APP_ENV=test` short-circuits AWS for local/CI. `boots` needs no secret — SES auth is via its instance IAM role only.
- **Network boundary:** browser → `maps` only. `dora` sits behind a private boundary; the only path to it from outside is `maps` (server-side calls + the `/api/v1/*` proxy for `diego`).

## Repos

| Repo | Remote |
|---|---|
| dora-learner-1 | `gitlab.example.com/example-group/dora-learner-1` |
| maps-learner-1 | `gitlab.example.com/example-group/maps-learner-1` |
| diego-learner-1 | `gitlab.example.com/example-group/diego-learner-1` |
| boots-learner-1 | `gitlab.example.com/example-group/boots-learner-1` |
| procal-infra-1 | `gitlab.example.com/example-group/procal-infra-1` (this repo) |

> Per-service internal diagrams live in each repo's `ARCHITECTURE.md`. This file is the cross-service map. Infra-as-code (ALB, RDS, SQS, Secrets Manager definitions) is **not yet populated** — to be added here.
