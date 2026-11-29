# dora — bring-up runbook (SSM-config golden-AMI model)

Ordered steps to take **dora** from nothing to serving, per env. Owners in brackets.
Region `ap-southeast-3`, account `123456789012`. Model: deps-only AMI + baked boot
oneshot; artifact pulled at boot; config in SSM; secrets in Secrets Manager.

> Two ordering rules that MUST hold (else boot/apply fails):
> 1. **shared before dora** — dora reads `remote_state.shared.outputs.rds_endpoint`;
>    the shared layer must be applied *with that output* first, or the read is null.
> 2. **version before dora apply** — the boot oneshot fails fast if
>    `/procal/g1/<env>/dora/deploy/version` is missing. Pin a version BEFORE the
>    dora ASG launches an instance (`desired=1`), or the first instance crash-loops.

---

## 0. One-time prerequisites (shared, per account)
- [A] Base golden AMI published: `aws ssm get-parameter --name /procal/g1/ami/base`
      → `ami-0123456789abcdef0` (Ubuntu 22.04 arm64, CIS-L1, Alloy). ✅ exists.
- [shared] Shared layer applied per env **including the `rds_endpoint` output**
      (RDS, VPC refs, subnets, SQS, IAM policies, dora secret). Gotcha #1.
- Unified artifact bucket `procal-g1-artifacts` exists.

## 1. Bake the dora AMI  [B / CaC repo]
Deps-only AMI (base + python + dora role: units, boot oneshot, migrate helper).
Rebake only on deps/role/boot-logic change — NOT on code change.
```
cd procal-config-1/packer
packer init .
packer build -only='dora.*' .        # reads base AMI from SSM; no -var needed
# -> publishes /procal/g1/ami/dora = <new ami id>
```
Verify: `aws ssm get-parameter --name /procal/g1/ami/dora --query Parameter.Value --output text`
(Last good bake: `ami-0123456789abcdef0`.)

## 2. Build + upload the app artifact  [B / app repo CI]
On the **self-hosted arm64 runner** (`procal-g1-shared-runner-1`) — venv is arch-native.
```
# app-repo CI job `build-dora-artifact`:
python3.10 -m venv .venv && .venv/bin/pip install -r requirements.txt
tar -czf dora-<ver>.tgz app alembic alembic.ini seed.py requirements.txt .venv
aws s3 cp dora-<ver>.tgz s3://procal-g1-artifacts/dora/<ver>/dora.tgz
```

## 3. Pin the version (gotcha #2)  [B / app repo CI deploy stage]
```
aws ssm put-parameter --region ap-southeast-3 \
  --name /procal/g1/<env>/dora/deploy/version --type String --overwrite --value <ver>
```
Do this BEFORE the first dora apply so the boot oneshot has a version to pull.

## 4. Apply infra  [C+B / Atlantis, plan-on-PR]
Order: shared (gotcha #1) → dora app layer. Via Atlantis PR comments, NOT laptop.
```
# shared already applied in step 0. Then:
# apps/dora: TF creates SSM config/*, LT (AMI from /procal/g1/ami/dora, IMDSv2 +
#   instance_metadata_tags, Environment tag), ASG, TG, IAM, secret, listener/dns.
```
The LT user_data is empty by design — the baked oneshot does boot work.

## 5. First instances boot  [automatic]
ASG launches from the dora AMI → `procal-dora-boot.service` oneshot runs:
IMDSv2 → ENV from `Environment` tag → read SSM version + config/* → pull
`dora/<ver>/dora.tgz` → render `/etc/procal-dora.env` (root:procal 0640) →
`procal-dora.service` starts (uvicorn :80).

## 6. Migrate + seed (only if the release carries a new alembic revision)  [B]
RDS is reachable only from inside dora-sg → run on ONE box via SSM:
```
aws ssm send-command --region ap-southeast-3 --document-name AWS-RunShellScript \
  --max-concurrency 1 --targets 'Key=tag:Name,Values=procal-g1-<env>-dora' \
  --parameters 'commands=["/usr/local/bin/procal-dora-migrate"]'
# runs: alembic upgrade head; seed.py   (migrations must be backward-compatible)
```

## 7. Smoke test
```
# on a dora box (SSM Session Manager):
systemctl is-active procal-dora        # active
curl -fsS http://localhost:80/health   # 200
# from the internal ALB DNS: curl -fsS http://dora.<domain>/health
```

---

## Later deploys (steady state)
- **Code change** → step 2 + 3 + `aws autoscaling start-instance-refresh
  --auto-scaling-group-name procal-g1-<env>-dora-asg`. No bake, no TF apply.
- **Deps / boot-logic change** → step 1 (rebake) → bump `/procal/g1/ami/dora` →
  Atlantis apply (new LT version) → refresh.
- **Config change** → `ssm put .../config/<key>` (via TF/Atlantis) → refresh
  (SSM is read at boot; refresh applies it — no LT re-version).
- **Rollback** → pin the previous version (step 3) → refresh.
