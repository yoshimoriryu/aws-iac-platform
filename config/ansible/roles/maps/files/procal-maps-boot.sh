#!/usr/bin/env bash

set -euo pipefail

APP_ROOT="/opt/procal-maps"
RENDERED_ENV="/etc/procal-maps.env"
IMDS="http://169.254.169.254/latest"

log() { echo "[procal-maps-boot] $*"; }
die() { echo "[procal-maps-boot] FATAL: $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# 1. IMDSv2 token
# ---------------------------------------------------------------------------
TOKEN="$(curl -sX PUT "${IMDS}/api/token" \
          -H "X-aws-ec2-metadata-token-ttl-seconds: 300")" \
  || die "failed to get IMDSv2 token"
[[ -n "$TOKEN" ]] || die "empty IMDSv2 token"

# ---------------------------------------------------------------------------
# 2. Environment
# ---------------------------------------------------------------------------
ENV="$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
        "${IMDS}/meta-data/tags/instance/Environment")" || true
[[ -n "$ENV" ]] || die "Environment tag not readable via IMDS metadata-tags"
log "environment: $ENV"

SSM_PREFIX="/procal/g1/${ENV}/maps"

# ---------------------------------------------------------------------------
# 3. Region
# ---------------------------------------------------------------------------
REGION="$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
           "${IMDS}/meta-data/placement/region")" || true
[[ -n "$REGION" ]] || REGION="ap-southeast-3"
log "region: $REGION"

# ---------------------------------------------------------------------------
# 4. Pinned deploy version
# ---------------------------------------------------------------------------
VER="$(aws ssm get-parameter \
        --region "$REGION" \
        --name "${SSM_PREFIX}/deploy/version" \
        --query 'Parameter.Value' --output text 2>/dev/null)" \
  || die "SSM param ${SSM_PREFIX}/deploy/version missing"
[[ -n "$VER" && "$VER" != "None" ]] || die "pinned version is empty at ${SSM_PREFIX}/deploy/version"
log "pinned version: $VER"

# ---------------------------------------------------------------------------
# 5. Non-secret config
# ---------------------------------------------------------------------------
CONFIG_RAW="$(aws ssm get-parameters-by-path \
        --region "$REGION" \
        --path "${SSM_PREFIX}/config/" \
        --recursive \
        --query 'Parameters[].[Name,Value]' \
        --output text)" \
  || die "failed to read config from ${SSM_PREFIX}/config/"

declare -A CFG=()
while IFS=$'\t' read -r name value; do
  [[ -z "$name" ]] && continue
  leaf="${name##*/}"
  CFG["$leaf"]="$value"
done <<< "$CONFIG_RAW"

artifacts_bucket="${CFG[artifacts_bucket]:-}"
[[ -n "$artifacts_bucket" ]]  || die "config/artifacts_bucket missing in SSM"

# ---------------------------------------------------------------------------
# 5b. Cross-service discovery: dora ALB DNS
# ---------------------------------------------------------------------------
dora_internal_url="$(aws ssm get-parameter \
        --region "$REGION" \
        --name "/procal/g1/${ENV}/dora/alb_dns" \
        --query 'Parameter.Value' --output text 2>/dev/null)" \
  || die "SSM param /procal/g1/${ENV}/dora/alb_dns missing"
[[ -n "$dora_internal_url" && "$dora_internal_url" != "None" ]] \
  || die "dora_internal_url empty at /procal/g1/${ENV}/dora/alb_dns"
log "dora_internal_url: ${dora_internal_url}"

# ---------------------------------------------------------------------------
# 6. Pull + extract artifact
# ---------------------------------------------------------------------------
TARBALL="/tmp/maps.tgz"
S3_URI="s3://${artifacts_bucket}/maps/${VER}/maps.tgz"
log "downloading ${S3_URI}"
aws s3 cp "$S3_URI" "$TARBALL" --region "$REGION" \
  || die "failed to download artifact ${S3_URI}"

log "extracting into ${APP_ROOT}"
rm -rf "${APP_ROOT:?}/"* "${APP_ROOT:?}/".[!.]* 2>/dev/null || true
tar -xzf "$TARBALL" -C "$APP_ROOT"
chown -R procal-maps:procal-maps "$APP_ROOT"
rm -f "$TARBALL"

# ---------------------------------------------------------------------------
# 7. Render env file
# ---------------------------------------------------------------------------
log "rendering ${RENDERED_ENV}"
umask 027
cat > "$RENDERED_ENV" <<EOF
APP_ENV=${ENV}
PORT=5173
AWS_REGION=${REGION}
DORA_INTERNAL_URL=http://${dora_internal_url}
EOF
chown root:procal-maps "$RENDERED_ENV"
chmod 0640 "$RENDERED_ENV"

log "boot deploy complete (version ${VER})"
