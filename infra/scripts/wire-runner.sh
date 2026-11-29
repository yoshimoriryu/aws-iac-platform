#!/usr/bin/env bash
# wire-runner.sh — one-command Bitbucket ⇄ self-hosted-runner wiring.
#
# We only have REPO admin on the shared workspace (no workspace admin), so this
# creates REPO-SCOPED runners — one per app repo — all running as containers on
# the single runner box (systemd template unit bb-runner@<repo>). What it does:
#
#   1. For each repo in $REPOS: creates a repo-scoped runner via the Bitbucket
#      runners API (repo admin is sufficient).
#   2. Writes all creds to Secrets Manager `procal/g1/shared/runner-token` as
#      {"runners": {"<repo>": {...}}}.
#   3. Re-registers the runner box in place via SSM Run Command — no box
#      replacement, no reboot.
#
# Auth (the ONE manual prerequisite — see docs "Bitbucket API token"):
#   BITBUCKET_AUTH="user:app_password"  → HTTP Basic, or
#   BITBUCKET_TOKEN="<access token>"    → Bearer, or
#   neither → read from Secrets Manager `procal/g1/shared/bitbucket-api-token`
#   (value: either "user:app_password" or a bare access token).
#   The credential's USER must be admin on each target repo.
#
# CAVEAT: the runners endpoint is Atlassian's INTERNAL API
# (api.bitbucket.org/internal/...) — stable in practice, community-standard,
# but unversioned. If it breaks, fall back to the manual UI flow documented in
# PROVISION-FROM-ZERO.md Phase 4.
#
# Usage:
#   ./scripts/wire-runner.sh --check         # permission preflight, NO changes
#   ./scripts/wire-runner.sh --check-create  # preflight + create/delete canary runner
#   ./scripts/wire-runner.sh                 # create + wire (fails if name taken)
#   ./scripts/wire-runner.sh --recreate      # delete existing runners, recreate
#   REPOS="dora-learner-1" ./scripts/wire-runner.sh   # subset of repos
#
# Requires: aws cli (SSO session), curl, python3.
set -euo pipefail

WORKSPACE="${BITBUCKET_WORKSPACE:-example-workspace}"
REPOS="${REPOS:-dora-learner-1 maps-learner-1 boots-learner-1}"
RUNNER_NAME="${RUNNER_NAME:-procal-g1-runner}"   # per-repo scope → same name is fine
RUNNER_LABELS='["self.hosted", "linux.arm64"]'
REGION="${AWS_REGION:-ap-southeast-3}"
RUNNER_SECRET_ID="procal/g1/shared/runner-token"
TOKEN_SECRET_ID="procal/g1/shared/bitbucket-api-token"
BOX_NAME_TAG="procal-g1-shared-runner"           # EC2 Name tag of the runner box
API="https://api.bitbucket.org"
RECREATE=0 CHECK=0 CHECK_CREATE=0
case "${1:-}" in
  --recreate)     RECREATE=1 ;;
  --check)        CHECK=1 ;;
  --check-create) CHECK=1; CHECK_CREATE=1 ;;
esac

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok()   { printf '  \033[1;32mOK\033[0m  %s\n' "$*"; }
bad()  { printf '  \033[1;31mFAIL\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
json() { python3 -c "import sys,json;d=json.load(sys.stdin);print($1)"; }

# ---- auth --------------------------------------------------------------------
CURL_AUTH=()
if [ -n "${BITBUCKET_AUTH:-}" ]; then
  CURL_AUTH=(-u "$BITBUCKET_AUTH")
elif [ -n "${BITBUCKET_TOKEN:-}" ]; then
  CURL_AUTH=(-H "Authorization: Bearer $BITBUCKET_TOKEN")
else
  say "No BITBUCKET_AUTH/BITBUCKET_TOKEN in env — reading $TOKEN_SECRET_ID from Secrets Manager"
  CRED="$(aws secretsmanager get-secret-value --region "$REGION" \
    --secret-id "$TOKEN_SECRET_ID" --query SecretString --output text)" \
    || die "cannot read $TOKEN_SECRET_ID — export BITBUCKET_AUTH='user:app_password' or seed that secret"
  case "$CRED" in
    *:*) CURL_AUTH=(-u "$CRED") ;;
    *)   CURL_AUTH=(-H "Authorization: Bearer $CRED") ;;
  esac
fi

bb() { # method path [json-body]
  local method="$1" path="$2" body="${3:-}"
  if [ -n "$body" ]; then
    curl -fsS -X "$method" "${CURL_AUTH[@]}" -H "Content-Type: application/json" \
      -d "$body" "$API$path"
  else
    curl -fsS -X "$method" "${CURL_AUTH[@]}" "$API$path"
  fi
}

# ---- identity + workspace ------------------------------------------------------
WHOAMI="$(bb GET /2.0/user | json "d.get('username') or d.get('display_name')")" \
  || die "credential rejected on GET /2.0/user — token invalid/expired?"
say "Authenticated as: $WHOAMI"

# Workspace uuid via the repo API, NOT /2.0/workspaces — scoped API tokens
# with only repository:* grants get 403 on the workspace endpoint, but the
# repo payload carries workspace.uuid and needs just read:repository.
FIRST_REPO="$(set -- $REPOS; echo "$1")"
WS_UUID="$(bb GET "/2.0/repositories/$WORKSPACE/$FIRST_REPO" | json "d['workspace']['uuid']")" \
  || die "cannot read repo $WORKSPACE/$FIRST_REPO — token needs read:repository:bitbucket"

repo_uuid() { bb GET "/2.0/repositories/$WORKSPACE/$1" | json "d['uuid']"; }
# May 403 under scoped API tokens (needs read:permission) — callers treat
# failure as 'unknown' and rely on the runners-API probe instead.
repo_perm() {
  bb GET "/2.0/user/permissions/repositories?q=repository.full_name%3D%22$WORKSPACE/$1%22" 2>/dev/null \
    | json "(d.get('values') or [{}])[0].get('permission','none')"
}
runners_path() { printf '/internal/repositories/%s/%s/pipelines-config/runners' "$WS_UUID" "$1"; }

# ---- preflight (--check / --check-create) ---------------------------------------
if [ "$CHECK" -eq 1 ]; then
  say "Preflight: repo access + runners API, workspace '$WORKSPACE'"
  FAILED=0
  for repo in $REPOS; do
    PERM="$(repo_perm "$repo" || echo unknown)"
    [ "$PERM" = "unknown" ] && say "  ($repo: permission API not readable with this token scope — probing runners API directly)"
    if [ "$PERM" != "admin" ] && [ "$PERM" != "unknown" ]; then
      bad "$repo — permission '$PERM' (need admin)"; FAILED=1; continue
    fi
    RUUID="$(repo_uuid "$repo" || true)"
    if [ -z "$RUUID" ]; then bad "$repo — cannot read repo"; FAILED=1; continue; fi
    if COUNT="$(bb GET "$(runners_path "$RUUID")?pagelen=100" | json "len(d.get('values',[]))" 2>/dev/null)"; then
      ok "$repo — runners API reachable ($COUNT runner(s) registered)"
    else
      bad "$repo — runners API call failed (403 = not repo admin, or internal API blocked)"; FAILED=1
    fi
  done
  if [ "$CHECK_CREATE" -eq 1 ] && [ "$FAILED" -eq 0 ]; then
    FIRST="$(set -- $REPOS; echo "$1")"
    RUUID="$(repo_uuid "$FIRST")"
    say "Canary: create + delete throwaway runner on $FIRST"
    RESP="$(bb POST "$(runners_path "$RUUID")" "{\"name\": \"wire-check-canary\", \"labels\": $RUNNER_LABELS}")" \
      || die "canary CREATE failed — repo admin is not enough here, or API changed"
    CANARY="$(printf '%s' "$RESP" | json "d['uuid']")"
    bb DELETE "$(runners_path "$RUUID")/$CANARY" >/dev/null \
      || die "canary created ($CANARY) but DELETE failed — remove it manually in $FIRST repo settings → Runners"
    ok "canary create/delete succeeded — full wiring will work"
  fi
  [ "$FAILED" -eq 0 ] && say "Preflight PASSED" || die "preflight failed — fix permissions above first"
  exit 0
fi

# ---- create runners per repo ------------------------------------------------------
SECRET_ENTRIES="{}"
for repo in $REPOS; do
  RUUID="$(repo_uuid "$repo")"
  RPATH="$(runners_path "$RUUID")"

  EXISTING_UUID="$(bb GET "$RPATH?pagelen=100" \
    | json "next((r['uuid'] for r in d.get('values',[]) if r['name']=='$RUNNER_NAME'),'')")"
  if [ -n "$EXISTING_UUID" ]; then
    if [ "$RECREATE" -eq 1 ]; then
      say "$repo: runner '$RUNNER_NAME' exists ($EXISTING_UUID) — deleting (--recreate)"
      bb DELETE "$RPATH/$EXISTING_UUID" >/dev/null
    else
      die "$repo: runner '$RUNNER_NAME' already exists. OAuth secret is only returned at creation — rerun with --recreate."
    fi
  fi

  say "$repo: creating repo-scoped runner '$RUNNER_NAME'"
  RESP="$(bb POST "$RPATH" "{\"name\": \"$RUNNER_NAME\", \"labels\": $RUNNER_LABELS}")"
  SECRET_ENTRIES="$(printf '%s' "$RESP" | python3 - "$SECRET_ENTRIES" "$repo" "$WS_UUID" "$RUUID" <<'PY'
import json, sys
resp = json.load(sys.stdin)
entries = json.loads(sys.argv[1])
entries[sys.argv[2]] = {
    "accountUuid":       sys.argv[3],
    "repositoryUuid":    sys.argv[4],
    "runnerUuid":        resp["uuid"],
    "oauthClientId":     resp["oauth_client"]["id"],
    "oauthClientSecret": resp["oauth_client"]["secret"],
}
print(json.dumps(entries))
PY
)"
done

# ---- secrets manager ------------------------------------------------------------
say "Writing creds for $(echo "$REPOS" | wc -w | tr -d ' ') runner(s) to $RUNNER_SECRET_ID"
aws secretsmanager put-secret-value --region "$REGION" \
  --secret-id "$RUNNER_SECRET_ID" \
  --secret-string "{\"runners\": $SECRET_ENTRIES}" >/dev/null

# ---- re-register the box in place via SSM ---------------------------------------
say "Locating runner box (tag Name=$BOX_NAME_TAG, state=running)"
IID="$(aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:Name,Values=$BOX_NAME_TAG" "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].InstanceId' --output text)"
if [ -z "$IID" ] || [ "$IID" = "None" ]; then
  say "Box not running — secret is set; it will self-register on next boot. Done."
  exit 0
fi

say "Re-registering in place on $IID via SSM"
CMD_ID="$(aws ssm send-command --region "$REGION" --instance-ids "$IID" \
  --document-name AWS-RunShellScript \
  --parameters '{"commands":["if [ -x /usr/local/bin/bb-runner-register ]; then /usr/local/bin/bb-runner-register; else echo PREDATES_MULTI_RUNNER_USERDATA >&2; exit 1; fi"]}' \
  --query 'Command.CommandId' --output text)"

STATUS=Pending
for _ in $(seq 1 30); do
  STATUS="$(aws ssm get-command-invocation --region "$REGION" \
    --command-id "$CMD_ID" --instance-id "$IID" \
    --query Status --output text 2>/dev/null || echo Pending)"
  case "$STATUS" in
    Success) break ;;
    Failed|Cancelled|TimedOut)
      ERR="$(aws ssm get-command-invocation --region "$REGION" --command-id "$CMD_ID" \
        --instance-id "$IID" --query StandardErrorContent --output text)"
      case "$ERR" in *PREDATES_MULTI_RUNNER_USERDATA*)
        die "box predates the multi-runner user-data — merge + apply the envs/shared PR (replaces the box; it self-registers at boot), then you're done. Secret is already set." ;;
      esac
      printf '%s\n' "$ERR" >&2; die "SSM re-register $STATUS" ;;
    *) sleep 4 ;;
  esac
done
[ "$STATUS" = "Success" ] || die "SSM re-register timed out (status $STATUS)"

# ---- wait for ONLINE --------------------------------------------------------------
say "Waiting for runner(s) to report ONLINE in Bitbucket"
DEADLINE=$((SECONDS + 150))
for repo in $REPOS; do
  RUUID="$(repo_uuid "$repo")"
  while :; do
    STATE="$(bb GET "$(runners_path "$RUUID")?pagelen=100" \
      | json "next((r.get('state',{}).get('status','') for r in d.get('values',[]) if r['name']=='$RUNNER_NAME'),'')" || echo '')"
    [ "$STATE" = "ONLINE" ] && { ok "$repo ONLINE"; break; }
    [ "$SECONDS" -ge "$DEADLINE" ] && die "$repo runner not ONLINE (last state '$STATE'). Check: aws ssm start-session --target $IID → journalctl -u bb-runner@$repo"
    sleep 4
  done
done
say "Wiring complete — all runners ONLINE."
