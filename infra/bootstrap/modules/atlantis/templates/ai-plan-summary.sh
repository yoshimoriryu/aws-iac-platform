#!/usr/bin/env bash
# AI blast-radius summary — Atlantis workflow run-step, fires right after plan.
# Risky-only: parses the plan JSON locally (free, deterministic) and calls
# Gemini ONLY when the plan destroys/replaces something or touches IAM / SG /
# route53. Clean adds-only plans produce no output at all.
#
# Output of this step is appended to Atlantis' own plan MR comment, so no
# GitLab token and no extra webhook traffic is needed here.
#
# FAIL-OPEN BY DESIGN: every failure path exits 0. An AI outage, a missing
# key, or malformed JSON must never block plan/apply. Only the plan step
# itself may fail a plan.
#
# Secrets: expects field "gemini_api_key" inside the same Secrets Manager
# secret that holds the Atlantis GitLab creds (name + region come from
# /etc/atlantis-ai.env, written by cloud-init). Key absent => silent no-op,
# fetched per-run so rotation needs no restart.

main() {
  [ -f /etc/atlantis-ai.env ] || return 0
  # shellcheck disable=SC1091
  . /etc/atlantis-ai.env
  : "${AI_SECRET_NAME:?}" "${AI_REGION:?}"
  [ -n "${PLANFILE:-}" ] && [ -f "$PLANFILE" ] || return 0

  TF="/var/lib/atlantis/bin/terraform${ATLANTIS_TERRAFORM_VERSION:-}"
  [ -x "$TF" ] || TF=terraform

  SHOW=$("$TF" show -json "$PLANFILE" 2>/dev/null) || return 0

  # Risky = anything deleted (covers destroy AND replace), or a change (not
  # no-op/read) to IAM / security-group / route53 resources. Only address,
  # type, actions and the replace reason are extracted — attribute values may
  # hold sensitive data and never leave the box.
  RISKY=$(printf '%s' "$SHOW" | jq -c '[.resource_changes[]?
    | select(
        ((.change.actions // []) | index("delete"))
        or (
          (.type // "" | test("^aws_(iam_|security_group|vpc_security_group|route53_)"))
          and ((.change.actions // []) | length > 0)
          and ((.change.actions // []) != ["no-op"])
          and ((.change.actions // []) != ["read"])
        )
      )
    | {address, type, actions: .change.actions, replace_reason: (.action_reason // null)}
  ]' 2>/dev/null) || return 0

  N=$(printf '%s' "$RISKY" | jq 'length' 2>/dev/null) || return 0
  [ "$N" -gt 0 ] 2>/dev/null || return 0

  KEY=$(aws secretsmanager get-secret-value --region "$AI_REGION" \
    --secret-id "$AI_SECRET_NAME" --query SecretString --output text 2>/dev/null \
    | jq -r '.gemini_api_key // empty' 2>/dev/null)
  [ -n "$KEY" ] || return 0

  STATS=$(printf '%s' "$SHOW" | jq -c '[.resource_changes[]?.change.actions // []]
    | {create: map(select(index("create"))) | length,
       delete: map(select(index("delete"))) | length,
       update: map(select(index("update"))) | length}' 2>/dev/null)

  PROMPT="Terraform plan for Atlantis project '${PROJECT_NAME:-unknown}' (repo ${BASE_REPO_NAME:-procal-infra-1}, MR !${PULL_NUM:-?}).
Overall action counts: $STATS
Risky changes (deletes/replaces and IAM/SG/route53 modifications):
$RISKY

Write a blast-radius note for the human who will type 'atlantis apply', max 8
short markdown bullet lines: what gets destroyed or replaced and whether that
interrupts service, what the IAM/SG/route53 changes expose or cut off, and the
one thing to double-check before applying. Plain language, no preamble, no
restating the JSON."

  REQ=$(jq -n --arg p "$PROMPT" \
    '{contents: [{parts: [{text: $p}]}], generationConfig: {temperature: 0.2}}') || return 0

  # --retry covers 429/5xx blips; --max-time caps the whole attempt chain so a
  # Gemini brownout can never stall the plan comment by more than ~30s.
  RESP=$(curl -sS --max-time 30 --retry 2 --retry-delay 3 -X POST \
    -H "x-goog-api-key: $KEY" -H "Content-Type: application/json" \
    -d "$REQ" \
    "https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL:-gemini-2.5-flash}:generateContent" \
    2>/dev/null) || return 0

  TEXT=$(printf '%s' "$RESP" | jq -r '.candidates[0].content.parts[0].text // empty' 2>/dev/null)
  [ -n "$TEXT" ] || return 0

  echo ""
  echo "#### 🤖 AI blast-radius summary ($N risky change(s) — advisory, verify against the plan)"
  echo "$TEXT"
  echo ""
  echo "(AI saw: resource addresses/types/actions from the plan JSON only — no attribute values, no state)"
}

main || true
exit 0
