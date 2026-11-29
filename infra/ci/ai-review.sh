#!/usr/bin/env bash
# AI terraform review for MRs: diff -> Gemini -> positioned MR comments with
# GitLab suggestion blocks (reviewer clicks Apply = commit). Advisory only:
# never edits the branch itself, never blocks the pipeline (allow_failure).
set -euo pipefail

: "${GEMINI_API_KEY:?masked CI variable}"
: "${GITLAB_API_TOKEN:?PAT with api scope, masked CI variable}"
GEMINI_MODEL="${GEMINI_MODEL:-gemini-2.5-flash}"
MR_API="$CI_API_V4_URL/projects/$CI_PROJECT_ID/merge_requests/$CI_MERGE_REQUEST_IID"

DIFF=$(git diff "$CI_MERGE_REQUEST_DIFF_BASE_SHA" HEAD -- '*.tf')
if [ -z "$DIFF" ]; then
  echo "no .tf changes in diff"
  exit 0
fi
if [ "${#DIFF}" -gt 80000 ]; then
  echo "diff is ${#DIFF} chars — truncating to 80000, tail not reviewed"
  DIFF=${DIFF:0:80000}
fi

# --- sibling-env context for drift detection ---
# dev/stg/prd mirror each other (envs/<env>/shared, envs/<env>/apps/<app>).
# For each changed file in one of those envs, attach the same file from the
# other two envs (content as of THIS branch — an MR that syncs all three shows
# consistent siblings and triggers nothing). nonprod/shared have no mirror.
SIBLINGS=""
CHANGED=$(git diff --name-only "$CI_MERGE_REQUEST_DIFF_BASE_SHA" HEAD -- '*.tf')
for f in $CHANGED; do
  case "$f" in
    terraform/envs/dev/*|terraform/envs/stg/*|terraform/envs/prd/*) ;;
    *) continue ;;
  esac
  env=${f#terraform/envs/}; env=${env%%/*}
  rest=${f#terraform/envs/"$env"/}
  for sib in dev stg prd; do
    [ "$sib" = "$env" ] && continue
    sf="terraform/envs/$sib/$rest"
    [ -f "$sf" ] || continue
    SIBLINGS="$SIBLINGS
--- $sf (sibling env, current content) ---
$(cat "$sf")"
  done
done
if [ "${#SIBLINGS}" -gt 60000 ]; then
  echo "sibling context is ${#SIBLINGS} chars — truncating to 60000"
  SIBLINGS=${SIBLINGS:0:60000}
fi

SYSTEM='You are a senior Terraform reviewer for the procal-g1 infrastructure repo.
Context: AWS ap-southeast-3, GitOps via Atlantis (plan/apply happens in the MR,
apply BEFORE merge, never from laptops), naming convention procal-g1-<env>-<thing>,
environments dev/stg/prd/nonprod/shared, reusable modules under terraform/modules,
secrets live in AWS Secrets Manager and are never written in code.
Review ONLY the diff you are given. Report real problems only:
- security: security groups open to 0.0.0.0/0 on non-public ports, missing encryption,
  public resources that should be private, IAM broader than needed, secrets in code
- correctness: wrong references, missing create_before_destroy where replacement causes
  an outage, floating AMI/version pins where the repo convention pins them
- convention: names/tags off the procal-g1-<env> pattern, hardcoded values that the
  surrounding code puts in variables
- cost: oversized instance types, resources duplicated per env that the repo shares
- drift: dev/stg/prd are parallel copies of the same component. When sibling-env
  file contents are provided, flag changes that silently diverge from the siblings
  with no plausible env-specific reason: security posture, tags, module source or
  version, provider/AMI pins, resource shape. Sizing, instance counts, AZs and
  CIDRs legitimately differ per env — never flag those. Also flag a fix in this
  diff that clearly belongs in the siblings too but is applied to one env only;
  anchor the finding to the changed file and name the lagging envs in `problem`.
Do NOT report formatting (terraform fmt is a separate gate) or style opinions.
line_start and line_end refer to the NEW file version, derived from @@ hunk headers.
replacement, when present, must be the complete replacement text for exactly those
lines, valid HCL, keeping the original indentation. Omit replacement when there is
no single obvious fix. If the diff is fine, return an empty array.'

REQ=$(jq -n --arg sys "$SYSTEM" --arg diff "$DIFF" --arg sibs "$SIBLINGS" '{
  system_instruction: {parts: [{text: $sys}]},
  contents: [{parts: ([{text: ("Unified git diff of *.tf changes in this merge request:\n\n" + $diff)}]
    + (if $sibs == "" then []
       else [{text: ("Sibling-environment files (NOT part of the diff — current content on this branch, provided as drift-detection context):\n" + $sibs)}]
       end))}],
  generationConfig: {
    temperature: 0.2,
    responseMimeType: "application/json",
    responseSchema: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          file:        {type: "STRING"},
          line_start:  {type: "INTEGER"},
          line_end:    {type: "INTEGER"},
          severity:    {type: "STRING", enum: ["HIGH", "MEDIUM", "LOW"]},
          category:    {type: "STRING", enum: ["security", "correctness", "convention", "cost", "drift"]},
          problem:     {type: "STRING"},
          replacement: {type: "STRING"}
        },
        required: ["file", "line_start", "line_end", "severity", "category", "problem"]
      }
    }
  }
}')

# --retry covers 429/5xx (free-tier Gemini throws 503 under load — seen twice).
RESP=$(curl -sS --fail-with-body --retry 3 --retry-delay 4 -X POST \
  -H "x-goog-api-key: $GEMINI_API_KEY" \
  -H "Content-Type: application/json" \
  -d "$REQ" \
  "https://generativelanguage.googleapis.com/v1beta/models/$GEMINI_MODEL:generateContent")

FINDINGS=$(printf '%s' "$RESP" | jq -r '.candidates[0].content.parts[0].text')
N=$(printf '%s' "$FINDINGS" | jq 'length')
echo "==> $N finding(s)"
[ "$N" = "0" ] && exit 0

REFS=$(curl -sS --fail-with-body -H "PRIVATE-TOKEN: $GITLAB_API_TOKEN" "$MR_API" | jq .diff_refs)
BASE=$(printf '%s' "$REFS" | jq -r .base_sha)
START=$(printf '%s' "$REFS" | jq -r .start_sha)
HEAD_SHA=$(printf '%s' "$REFS" | jq -r .head_sha)

# Self-describing scope footer: every AI comment states exactly what the model
# saw, so nobody over-trusts it ("why didn't AI catch X?" — X wasn't in scope).
SCOPE="this MR's .tf diff"
[ -n "$SIBLINGS" ] && SCOPE="$SCOPE + dev/stg/prd sibling files"
SCOPE="<sub>🔍 AI saw: $SCOPE — no module source, no state, no runtime info. Advisory only.</sub>"

FALLBACK=""
for i in $(seq 0 $((N - 1))); do
  F=$(printf '%s' "$FINDINGS" | jq ".[$i]")
  FILE=$(printf '%s' "$F" | jq -r .file)
  LS=$(printf '%s' "$F" | jq -r .line_start)
  LE=$(printf '%s' "$F" | jq -r .line_end)
  SEV=$(printf '%s' "$F" | jq -r .severity)
  CAT=$(printf '%s' "$F" | jq -r '.category // "general"')
  PROB=$(printf '%s' "$F" | jq -r .problem)
  REPL=$(printf '%s' "$F" | jq -r '.replacement // empty')
  [ "$LE" -lt "$LS" ] && LE=$LS

  BODY="**AI review — $SEV $CAT**: $PROB"
  if [ -n "$REPL" ]; then
    BODY="$BODY

\`\`\`suggestion:-0+$((LE - LS))
$REPL
\`\`\`"
  fi
  BODY="$BODY

$SCOPE"

  CODE=$(curl -sS -o /tmp/note.out -w '%{http_code}' -X POST \
    -H "PRIVATE-TOKEN: $GITLAB_API_TOKEN" \
    --data-urlencode "body=$BODY" \
    --data-urlencode "position[position_type]=text" \
    --data-urlencode "position[base_sha]=$BASE" \
    --data-urlencode "position[start_sha]=$START" \
    --data-urlencode "position[head_sha]=$HEAD_SHA" \
    --data-urlencode "position[new_path]=$FILE" \
    --data-urlencode "position[new_line]=$LS" \
    "$MR_API/discussions")
  if [ "${CODE#2}" != "$CODE" ]; then
    echo "posted: $FILE:$LS $SEV"
  else
    echo "positioned comment rejected ($CODE) for $FILE:$LS — falling back to plain note"
    FALLBACK="$FALLBACK
- \`$FILE:$LS\` **$SEV $CAT** — $PROB"
  fi
done

if [ -n "$FALLBACK" ]; then
  curl -sS --fail-with-body -X POST -H "PRIVATE-TOKEN: $GITLAB_API_TOKEN" \
    --data-urlencode "body=**AI review** (could not pin to diff lines):$FALLBACK

$SCOPE" \
    "$MR_API/discussions" > /dev/null
  echo "fallback note posted"
fi

# Findings exist -> exit nonzero so the job shows the warning badge
# (allow_failure keeps it non-blocking). Green = genuinely clean diff.
echo "==> $N finding(s) posted — marking job as warned"
exit 1
