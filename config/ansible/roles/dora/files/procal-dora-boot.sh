#!/usr/bin/env bash
#
# procal-dora-boot.sh — BOOT-TIME deploy for dora (SSM-config model).
#
# Runs once per boot as the `procal-dora-boot.service` oneshot, BEFORE
# procal-dora.service. This LOGIC is BAKED into the AMI — there is NO Terraform
# user-data script. The box discovers everything itself:
#   1. read an IMDSv2 token
#   2. read ENV from the instance's own `Environment` TAG via IMDS metadata-tags
#   3. read the region from IMDS placement (default ap-southeast-3)
#   4. read the PINNED deploy version from SSM (fail fast — never "latest")
#   5. read non-secret config from SSM by path
#   6. pull the pinned artifact from S3, extract into /opt/procal-dora
#   7. render /etc/procal-dora.env (non-secret; secrets stay in Secrets Manager)
#
# It does NOT run DB migrations or seed — the app deploy pipeline does that as a
# separate gated stage via the procal-dora-migrate helper. Secrets (DB_PASSWORD /
# JWT_SECRET) are fetched by the app at runtime from Secrets Manager via
# SECRET_NAME + the instance IAM profile.

set -euo pipefail

APP_ROOT="/opt/procal-dora"
RENDERED_ENV="/etc/procal-dora.env"
IMDS="http://169.254.169.254/latest"

log() { echo "[procal-dora-boot] $*"; }
die() { echo "[procal-dora-boot] FATAL: $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 1. IMDSv2 token (short TTL — we only need it for this boot run).
# ---------------------------------------------------------------------------
TOKEN="$(curl -sX PUT "${IMDS}/api/token" \
          -H "X-aws-ec2-metadata-token-ttl-seconds: 300")" \
  || die "failed to get IMDSv2 token"
[[ -n "$TOKEN" ]] || die "empty IMDSv2 token"

# ---------------------------------------------------------------------------
# 2. ENV from the instance TAG via IMDS metadata-tags. Requires the launch
#    template to enable instance metadata tags AND set an `Environment` tag.
# ---------------------------------------------------------------------------
ENV="$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
        "${IMDS}/meta-data/tags/instance/Environment")" || true
[[ -n "$ENV" ]] || die "Environment tag not readable via IMDS metadata-tags — enable instance metadata tags and set an 'Environment' tag on the instance"
log "environment: $ENV"

SSM_PREFIX="/procal/g1/${ENV}/dora"

# ---------------------------------------------------------------------------
# 3. Region — from IMDS placement, default ap-southeast-3.
# ---------------------------------------------------------------------------
REGION="$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
           "${IMDS}/meta-data/placement/region")" || true
[[ -n "$REGION" ]] || REGION="ap-southeast-3"
log "region: $REGION"

# ---------------------------------------------------------------------------
# 4. Pinned deploy version — FAIL FAST if missing.
#    This is the first-boot-before-first-deploy guard: an instance must not come
#    up with an undefined/"latest" version. The deploy pipeline sets this param.
# ---------------------------------------------------------------------------
VER="$(aws ssm get-parameter \
        --region "$REGION" \
        --name "${SSM_PREFIX}/deploy/version" \
        --query 'Parameter.Value' --output text 2>/dev/null)" \
  || die "SSM param ${SSM_PREFIX}/deploy/version missing — no pinned version to deploy (first boot before first deploy?)"
[[ -n "$VER" && "$VER" != "None" ]] || die "pinned version is empty at ${SSM_PREFIX}/deploy/version"
log "pinned version: $VER"

# ---------------------------------------------------------------------------
# 5. Non-secret config — read all params under config/ into shell vars.
#    Names come back as the leaf (e.g. rds_host, sqs_url, artifacts_bucket, ...).
# ---------------------------------------------------------------------------
CONFIG_RAW="$(aws ssm get-parameters-by-path \
        --region "$REGION" \
        --path "${SSM_PREFIX}/config/" \
        --recursive \
        --query 'Parameters[].[Name,Value]' \
        --output text)" \
  || die "failed to read config from ${SSM_PREFIX}/config/"

# turn "<full/name>\t<value>" rows into leaf shell vars
declare -A CFG=()
while IFS=$'\t' read -r name value; do
  [[ -z "$name" ]] && continue
  leaf="${name##*/}"        # strip path, keep last segment
  CFG["$leaf"]="$value"
done <<< "$CONFIG_RAW"

# expected config leaves (see SSM contract with infra)
rds_host="${CFG[rds_host]:-}"
sqs_url="${CFG[sqs_url]:-}"
secret_name="${CFG[secret_name]:-}"
maps_url="${CFG[maps_url]:-}"
artifacts_bucket="${CFG[artifacts_bucket]:-}"
bootstrap_admin_email="${CFG[bootstrap_admin_email]:-}"
bootstrap_admin_name="${CFG[bootstrap_admin_name]:-}"
bootstrap_pm_email="${CFG[bootstrap_pm_email]:-}"
bootstrap_pm_name="${CFG[bootstrap_pm_name]:-}"
bootstrap_approver_email="${CFG[bootstrap_approver_email]:-}"
bootstrap_approver_name="${CFG[bootstrap_approver_name]:-}"

# minimum viable config to boot the app
[[ -n "$artifacts_bucket" ]] || die "config/artifacts_bucket missing in SSM"
[[ -n "$secret_name" ]]      || die "config/secret_name missing in SSM"
[[ -n "$rds_host" ]]         || die "config/rds_host missing in SSM"

# ---------------------------------------------------------------------------
# 6. Pull pinned artifact from S3 and extract into /opt/procal-dora.
# ---------------------------------------------------------------------------
TARBALL="/tmp/dora.tgz"
S3_URI="s3://${artifacts_bucket}/dora/${VER}/dora.tgz"
log "downloading ${S3_URI}"
aws s3 cp "$S3_URI" "$TARBALL" --region "$REGION" \
  || die "failed to download artifact ${S3_URI}"

log "extracting into ${APP_ROOT}"
# clean the app root so a redeploy/rollback is a full replace, not an overlay
rm -rf "${APP_ROOT:?}/"* "${APP_ROOT:?}/".[!.]* 2>/dev/null || true
tar -xzf "$TARBALL" -C "$APP_ROOT"
chown -R procal:procal "$APP_ROOT"
rm -f "$TARBALL"

# ---------------------------------------------------------------------------
# 7. Render non-secret env file (root:procal 0640 — group must match the
#    service's Group=procal so uvicorn can read it). Secrets are NOT written here;
#    the app fetches DB_PASSWORD / JWT_SECRET from Secrets Manager by SECRET_NAME.
# ---------------------------------------------------------------------------
log "rendering ${RENDERED_ENV}"
umask 027
cat > "$RENDERED_ENV" <<EOF
APP_ENV=${ENV}
PORT=80
AWS_REGION=${REGION}
SECRET_NAME=${secret_name}
RDS_HOST=${rds_host}
SQS_QUEUE_URL=${sqs_url}
MAPS_URL=${maps_url}
JWT_ALGORITHM=HS256
JWT_EXPIRE_MINUTES=60
BOOTSTRAP_ADMIN_EMAIL=${bootstrap_admin_email}
BOOTSTRAP_ADMIN_NAME=${bootstrap_admin_name}
BOOTSTRAP_PM_EMAIL=${bootstrap_pm_email}
BOOTSTRAP_PM_NAME=${bootstrap_pm_name}
BOOTSTRAP_APPROVER_EMAIL=${bootstrap_approver_email}
BOOTSTRAP_APPROVER_NAME=${bootstrap_approver_name}
EOF
chown root:procal "$RENDERED_ENV"
chmod 0640 "$RENDERED_ENV"

log "boot deploy complete — procal-dora.service will now start (version ${VER})"
