# DEPLOY — Procal manual deployment runbook (single source)

Step-by-step **manual** deploy of every Procal service onto its own EC2 instance.
**No containers** — services run as native binaries under `systemd` (learning setup).
Architecture: **arm64 / AWS Graviton** throughout.

This is the operational how-to. The *design rationale* (why build-once, why SSM,
rollback doctrine, cross-service compatibility) lives in
[`COLLABORATION.md`](./COLLABORATION.md) §5–§6 & §8.

> `<BRACKETS>` = values you fill (instance IDs, ARNs, endpoints, domain).

---

## 0. Services at a glance

| Service | Lang | Artifact (arm64) | Port | ALB | Secrets Mgr | This doc |
|---------|------|------------------|------|-----|-------------|----------|
| `dora`  | Python/FastAPI | `dora-<ver>-linux-arm64.tar.gz` (app+venv) | 8000 | internal | yes (DB pw, JWT) | §3 |
| `maps`  | Next.js (standalone) | `maps-<ver>.tar.gz` | 5173 | public | no | §4 |
| `boots` | Go (static) | `boots-<ver>-linux-arm64` (binary) | — | none | no (IAM role → SES API) | §5 |
| `diego` | SwiftUI iOS | — | — | — | — | §6 (not EC2) |

Conventions used everywhere below:
- **Build once, promote the same artifact** (COLLABORATION.md §5). Don't rebuild per env.
- **Storage:** `s3://procal-artifacts/<service>/<version>/<artifact-file>`.
- **On-instance root:** `/opt/<service>/`. **Unit:** `/etc/systemd/system/<service>.service`.
- **Non-secret config** → systemd `EnvironmentFile` (`/etc/<service>/<service>.env`).
- **Secrets** → AWS Secrets Manager, fetched by the app at startup via the
  instance's **IAM instance profile**. Never written to disk.
- `<ver>` = svu tag (e.g. `v1.3.0`); pre-tag builds append short sha.

---

## 1. Prerequisites

**On your laptop / builder:**
- AWS CLI v2, authenticated to the account, default region `ap-southeast-3`.
- `svu` (optional, for versioning): `go install github.com/caarlos0/svu@latest`.
- For **boots**: Go toolchain (cross-compiles to arm64 from any OS).
- For **dora** and **maps**: a **Linux arm64 builder** — native artifacts are
  arch-specific. Options, in order of simplicity:
  1. A small **Graviton EC2** (`t4g.small`, AL2023 arm64) used only to build.
  2. Apple Silicon Mac running a **Linux arm64 VM** (UTM/Lima/Multipass).
  3. Build *on the target instance itself* (fine for a learning setup — install
     the toolchain, build, then strip it back).
  > Building dora's venv or maps' bundle on **macOS** will NOT run on Linux —
  > Python wheels (asyncpg) and Next's SWC binaries are platform+arch native.

**In AWS (one-time, shared):**
- S3 bucket `procal-artifacts` (region `ap-southeast-3`).
- Secrets Manager entries for dora and boots (see each service for keys).
- RDS PostgreSQL, SQS queue + DLQ, SES (DKIM; `boots` sends via the SES API using its
  instance IAM role, not SMTP+secret), two ALBs (public→maps, internal→dora).
  These are Terraform's job — see [`PLAN.md`](./PLAN.md). This doc assumes they exist.

---

## 2. Provision an instance (one-time, per service)

Each service gets **its own** instance. Repeat per service.

```bash
# 2.1 Launch — Amazon Linux 2023, arm64 AMI, Graviton type (e.g. t4g.small)
#     dora/boots → private subnet; maps → private subnet behind public ALB.
#     Attach the per-service IAM instance profile (perms table below).

# 2.2 Tag (COLLABORATION.md §12 — required for cost tracking):
#     Team=G1C3  Project=procal  Environment=<dev|staging|prod>  ManagedBy=terraform
```

**Per-service IAM instance-profile permissions & security group:**

| Service | IAM (minimum) | SG inbound | SG outbound |
|---------|---------------|-----------|-------------|
| dora  | `secretsmanager:GetSecretValue` (dora secret), `sqs:SendMessage`, SSM core | `:8000` from internal-ALB SG | 5432 (RDS), 443 (AWS) |
| maps  | S3 read (artifacts), SSM core | `:5173` from public-ALB SG | 443, dora-internal-ALB |
| boots | `ses:SendEmail`/`ses:SendRawEmail` (scoped to the verified identity), `sqs:Receive/Delete/GetQueueAttributes`, SSM core | none | 443 (AWS) |

**Create the service user + dirs on each box** (via SSM Session Manager shell):

```bash
sudo useradd --system --no-create-home <service>     # dora | maps | boots
sudo mkdir -p /opt/<service> /etc/<service>
```

**Install the runtime** (skip for boots — static binary):

```bash
# dora box:
sudo dnf install -y python3.11 python3.11-pip
# maps box:
sudo dnf install -y nodejs20         # node -v must be >= 18.18
```

---

## 3. dora (FastAPI backend)

### 3.1 Build (on the arm64 Linux builder)

```bash
# in the dora repo
python3.11 -m venv venv
./venv/bin/pip install -r requirements.txt
VERSION=$(svu next 2>/dev/null || echo v0.0.0)
tar -czf "dora-${VERSION}-linux-arm64.tar.gz" \
    app alembic alembic.ini seed.py requirements.txt venv
```

### 3.2 Ship to S3 → pull on box

```bash
# laptop/builder:
aws s3 cp dora-${VERSION}-linux-arm64.tar.gz \
  s3://procal-artifacts/dora/${VERSION}/ --region ap-southeast-3
# on the dora box (Session Manager):
aws s3 cp s3://procal-artifacts/dora/${VERSION}/dora-${VERSION}-linux-arm64.tar.gz /tmp/ --region ap-southeast-3
```

### 3.3 Unpack

```bash
sudo tar -xzf /tmp/dora-${VERSION}-linux-arm64.tar.gz -C /opt/dora
sudo chown -R dora:dora /opt/dora
# layout: /opt/dora/{app,alembic,alembic.ini,seed.py,requirements.txt,venv}
```

### 3.4 Non-secret env — `/etc/dora/dora.env` (root:dora, 0640)

```ini
APP_ENV=production
AWS_REGION=ap-southeast-3
SECRET_NAME=<your-dora-secret>           # code default: mentor-dora-tsim-sm-1
RDS_HOST=<RDS_ENDPOINT>
DB_SSL_CA=/opt/dora/rds-ca.pem           # optional; enables RDS TLS
MAPS_URL=https://procal.<your-domain>
SQS_QUEUE_URL=<SQS_QUEUE_URL>
BOOTSTRAP_ADMIN_EMAIL=<admin@you>
BOOTSTRAP_PM_EMAIL=<pm@you>
BOOTSTRAP_APPROVER_EMAIL=<approver@you>
```

Secrets manager provides `DB_PASSWORD` + `JWT_SECRET` at startup — not in this file.

### 3.5 systemd — `/etc/systemd/system/dora.service`

```ini
[Unit]
Description=dora FastAPI backend
After=network-online.target
Wants=network-online.target

[Service]
User=dora
WorkingDirectory=/opt/dora
EnvironmentFile=/etc/dora/dora.env
ExecStart=/opt/dora/venv/bin/uvicorn app.main:app --host 0.0.0.0 --port 8000
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
```

### 3.6 Schema + seed (first deploy only)

dora has **no Alembic revisions** — tables are created at runtime by
`Base.metadata.create_all`; `seed.py` seeds bootstrap users + rate card:

```bash
cd /opt/dora
set -a; . /etc/dora/dora.env; set +a
sudo -u dora ./venv/bin/python seed.py
```

### 3.7 Start + smoke

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now dora.service
curl -fsS http://localhost:8000/health
```

---

## 4. maps (Next.js frontend + BFF)

### 4.1 Build (on the arm64 Linux builder)

`next.config.mjs` has `output: "standalone"`.

```bash
# in the maps repo
npm ci
npm run build
VERSION=$(svu next 2>/dev/null || echo v0.0.0)
# Next does NOT copy these into standalone — do it manually or you get 404s:
cp -r .next/static .next/standalone/.next/static
cp -r public        .next/standalone/public 2>/dev/null || true
tar -C .next/standalone -czf "maps-${VERSION}.tar.gz" .
```

### 4.2 Ship → pull

```bash
aws s3 cp maps-${VERSION}.tar.gz s3://procal-artifacts/maps/${VERSION}/ --region ap-southeast-3
# on the maps box:
aws s3 cp s3://procal-artifacts/maps/${VERSION}/maps-${VERSION}.tar.gz /tmp/ --region ap-southeast-3
```

### 4.3 Unpack

```bash
sudo tar -xzf /tmp/maps-${VERSION}.tar.gz -C /opt/maps
sudo chown -R maps:maps /opt/maps
# layout: /opt/maps/{server.js,.next/,public/,package.json}
```

### 4.4 Non-secret env — `/etc/maps/maps.env`

```ini
NODE_ENV=production
PORT=5173
HOSTNAME=0.0.0.0
DORA_INTERNAL_URL=http://<dora-internal-alb>
```

### 4.5 systemd — `/etc/systemd/system/maps.service`

```ini
[Unit]
Description=maps Next.js BFF
After=network-online.target
Wants=network-online.target

[Service]
User=maps
WorkingDirectory=/opt/maps
EnvironmentFile=/etc/maps/maps.env
ExecStart=/usr/bin/node /opt/maps/server.js
Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
```

### 4.6 Start + smoke

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now maps.service
curl -fsS http://localhost:5173/health     # force-static, built at compile time
```

---

## 5. boots (Go SQS email worker)

### 5.1 Build (cross-compile from anywhere → arm64)

```bash
# in the boots repo
VERSION=$(svu next 2>/dev/null || echo v0.0.0)
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 \
  go build -o "boots-${VERSION}-linux-arm64" ./cmd/boots
```

### 5.2 Ship → pull

```bash
aws s3 cp boots-${VERSION}-linux-arm64 s3://procal-artifacts/boots/${VERSION}/ --region ap-southeast-3
# on the boots box:
aws s3 cp s3://procal-artifacts/boots/${VERSION}/boots-${VERSION}-linux-arm64 /tmp/ --region ap-southeast-3
```

### 5.3 Install

```bash
sudo install -m 0755 -o boots -g boots /tmp/boots-${VERSION}-linux-arm64 /opt/boots/boots
```

### 5.4 Non-secret env — `/etc/boots/boots.env`

```ini
APP_ENV=production
AWS_REGION=ap-southeast-3
SES_REGION=ap-southeast-1                # SES is only usable here, not ap-southeast-3
SQS_QUEUE_URL=<SQS_QUEUE_URL>
MAPS_URL=https://procal.<your-domain>
EMAIL_FROM_ADDRESS=user@example.com
EMAIL_FROM_NAME=Procal
```

No secret involved — boots sends via the SES API (`sesv2.SendEmail`), authenticated purely through the instance's IAM role (`ses:SendEmail`/`ses:SendRawEmail`).

### 5.5 systemd — `/etc/systemd/system/boots.service`

```ini
[Unit]
Description=boots SQS email worker
After=network-online.target
Wants=network-online.target

[Service]
User=boots
EnvironmentFile=/etc/boots/boots.env
ExecStart=/opt/boots/boots
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
```

### 5.6 Start + smoke (no HTTP)

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now boots.service
systemctl is-active boots.service
aws sqs get-queue-attributes --region ap-southeast-3 \
  --queue-url <DLQ_URL> --attribute-names ApproximateNumberOfMessages   # DLQ not growing
```

---

## 6. diego (iOS) — not EC2

diego does not deploy to a server. Distribution = **TestFlight** (Xcode Cloud or
fastlane). The per-build API base URL points at dora via the maps `/api/v1` proxy.
Set the real `DEVELOPMENT_TEAM` in `project.yml` then `xcodegen generate`.
Full detail: [`COLLABORATION.md`](./COLLABORATION.md) §10.

---

## 7. Rollback (any service)

Re-pull the **previous** version's artifact, overwrite `/opt/<service>`, restart.
Flat layout → rollback is a re-deploy, not a symlink swap (COLLABORATION.md §6).

```bash
V=<PREV_VERSION>
# dora / maps (tarball):
aws s3 cp s3://procal-artifacts/<svc>/$V/<svc>-$V*.tar.gz /tmp/
sudo rm -rf /opt/<svc>/* && sudo tar -xzf /tmp/<svc>-$V*.tar.gz -C /opt/<svc>
# boots (binary):
aws s3 cp s3://procal-artifacts/boots/$V/boots-$V-linux-arm64 /tmp/
sudo install -m 0755 -o boots -g boots /tmp/boots-$V-linux-arm64 /opt/boots/boots
# then:
sudo systemctl restart <svc>.service
```

---

## 8. Smoke matrix

| Service | Check |
|---------|-------|
| dora  | `curl -fsS http://localhost:8000/health` |
| maps  | `curl -fsS http://localhost:5173/health` |
| boots | `systemctl is-active boots` + DLQ `ApproximateNumberOfMessages` flat |

---

## 9. Troubleshooting

- **Unit flaps / won't stay up** → `journalctl -u <svc>.service -e`.
  - dora/boots: usually Secrets Manager unreachable → check the instance profile.
  - boots: missing `SQS_QUEUE_URL` → it errors immediately on start.
- **maps loads but unstyled (404 on /_next/static)** → forgot the
  `cp .next/static` step in §4.1.
- **maps reaches localhost instead of dora** → `DORA_INTERNAL_URL` unset; it
  silently defaults to `http://localhost:8000` and fails at request time, not boot.
- **dora can't reach DB** → DB URL is `postgresql+asyncpg://dora:<pw>@<RDS_HOST>:5432/dora`;
  the `dora` DB + user must exist on RDS, and SG must allow 5432.
- **Built on the wrong arch** → "exec format error" (binary) or import error on
  asyncpg/SWC (tarball) → rebuild on a Linux **arm64** builder (§1).
- **Edited a `.service` file** → always `sudo systemctl daemon-reload` before restart.
