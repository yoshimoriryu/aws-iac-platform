#!/usr/bin/env bash
#
# procal-boots-boot.sh — BOOT-TIME deploy for boots (SSM-config / pull-at-boot).
#
# Runs once per boot as the `procal-boots-boot.service` oneshot, BEFORE
# procal-boots.service. This LOGIC is BAKED into the AMI — there is NO Terraform
# user-data. The box discovers everything itself:
#   1. IMDSv2 token
#   2. ENV from the instance's own `Environment` TAG via IMDS metadata-tags
#   3. region from IMDS placement (default ap-southeast-3)
#   4. PINNED deploy version from SSM (fail fast — never "latest")
#   5. non-secret config from SSM by path
#   6. pull the pinned boots binary from S3 into /opt/procal-boots/boots
#   7. render /etc/procal-boots.env (non-secret; no secret at all is involved)
#
# boots is headless (no DB, no migrate). It sends email via the SES API
# (sesv2.SendEmail) directly, authenticated purely through the instance's own
# IAM role (ses:SendEmail/ses:SendRawEmail) — no SMTP, no static credentials,
# nothing fetched from Secrets Manager.

set -euo pipefail

APP_ROOT="/opt/procal-boots"
BIN="${APP_ROOT}/boots"
RENDERED_ENV="/etc/procal-boots.env"
IMDS="http://169.254.169.254/latest"

log() { echo "[procal-boots-boot] $*"; }
die() { echo "[procal-boots-boot] FATAL: $*" >&2; exit 1; }

# 1. IMDSv2 token
TOKEN="$(curl -sX PUT "${IMDS}/api/token" \
          -H "X-aws-ec2-metadata-token-ttl-seconds: 300")" \
  || die "failed to get IMDSv2 token"
[[ -n "$TOKEN" ]] || die "empty IMDSv2 token"

# 2. ENV from the instance Environment tag (requires instance_metadata_tags=enabled)
ENV="$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
        "${IMDS}/meta-data/tags/instance/Environment")" || true
[[ -n "$ENV" ]] || die "Environment tag not readable via IMDS metadata-tags — enable instance metadata tags and set an 'Environment' tag"
log "environment: $ENV"

SSM_PREFIX="/procal/g1/${ENV}/boots"

# 3. region
REGION="$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
           "${IMDS}/meta-data/placement/region")" || true
[[ -n "$REGION" ]] || REGION="ap-southeast-3"
log "region: $REGION"

# 4. pinned deploy version — FAIL FAST if missing (first-boot-before-first-deploy guard)
VER="$(aws ssm get-parameter --region "$REGION" \
        --name "${SSM_PREFIX}/deploy/version" \
        --query 'Parameter.Value' --output text 2>/dev/null)" \
  || die "SSM ${SSM_PREFIX}/deploy/version missing — no pinned version (first boot before first deploy?)"
[[ -n "$VER" && "$VER" != "None" ]] || die "pinned version empty at ${SSM_PREFIX}/deploy/version"
log "pinned version: $VER"

# 5. non-secret config under config/ into leaf shell vars
CONFIG_RAW="$(aws ssm get-parameters-by-path --region "$REGION" \
        --path "${SSM_PREFIX}/config/" --recursive \
        --query 'Parameters[].[Name,Value]' --output text)" \
  || die "failed to read config from ${SSM_PREFIX}/config/"

declare -A CFG=()
while IFS=$'\t' read -r name value; do
  [[ -z "$name" ]] && continue
  CFG["${name##*/}"]="$value"
done <<< "$CONFIG_RAW"

sqs_url="${CFG[sqs_url]:-}"
maps_url="${CFG[maps_url]:-}"
artifacts_bucket="${CFG[artifacts_bucket]:-}"
email_from_address="${CFG[email_from_address]:-}"
email_from_name="${CFG[email_from_name]:-Project Cost Calculator}"
# OTel endpoints — optional: empty means telemetry stays disabled in the app.
otel_metrics_endpoint="${CFG[otel_metrics_endpoint]:-}"
otel_traces_endpoint="${CFG[otel_traces_endpoint]:-}"

[[ -n "$artifacts_bucket" ]] || die "config/artifacts_bucket missing in SSM"
[[ -n "$sqs_url" ]]          || die "config/sqs_url missing in SSM"

# 6. pull pinned binary from S3 (full replace so rollback is clean)
S3_URI="s3://${artifacts_bucket}/boots/${VER}/boots"
log "downloading ${S3_URI}"
install -d -o procal -g procal "$APP_ROOT"
aws s3 cp "$S3_URI" "$BIN" --region "$REGION" || die "failed to download ${S3_URI}"
chown procal:procal "$BIN"
chmod 0755 "$BIN"

# 7. render non-secret env file (root:procal 0640 — group matches the service's Group=procal)
log "rendering ${RENDERED_ENV}"
umask 027
cat > "$RENDERED_ENV" <<EOF
APP_ENV=${ENV}
AWS_REGION=${REGION}
SES_REGION=ap-southeast-1
SQS_QUEUE_URL=${sqs_url}
MAPS_URL=${maps_url}
EMAIL_FROM_ADDRESS=${email_from_address}
EMAIL_FROM_NAME=${email_from_name}
OTEL_METRICS_ENDPOINT=${otel_metrics_endpoint}
OTEL_TRACES_ENDPOINT=${otel_traces_endpoint}
EOF
chown root:procal "$RENDERED_ENV"
chmod 0640 "$RENDERED_ENV"

log "boot deploy complete — procal-boots.service will now start (version ${VER})"
