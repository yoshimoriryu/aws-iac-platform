# AI in the procal-g1 delivery pipeline — proposal & pitch

One page for mentors: what LLM assistance is already running in this repo, what
we are adding, why it is safe, and what it costs. Companion doc:
[ai-review.md](ai-review.md) (mechanics of the MR review job).

## The problem

Three environments (dev/stg/prd) are parallel copies by design. Humans keep
them aligned by discipline alone, and discipline fails quietly: a fix lands in
dev and never reaches prd, a security-group tweak diverges, a pin floats in one
env. Review catches what reviewers happen to look at; nobody diffs three envs
by hand on every MR. And before every `atlantis apply`, someone must read a
plan wall-of-text and decide if it is destructive — under time pressure, plans
get skimmed.

## What runs today (evidence, not slideware)

`ai-review` CI job on every MR touching `*.tf`: sends the diff to Gemini, posts
findings as positioned MR comments with GitLab **suggestion blocks** — a human
clicks *Apply suggestion*, GitLab makes the commit. Advisory, non-blocking,
already merged and green.

## What this change adds

1. **Env-drift detection (CI, extends `ci/ai-review.sh`).** When an MR touches
   `terraform/envs/{dev,stg,prd}/…`, the job attaches the sibling envs' version
   of the same files as context. The model flags accidental divergence
   (security posture, tags, module versions, pins) and stays silent on expected
   per-env differences (sizing, counts, CIDRs). Findings carry a `drift`
   category and the same one-click suggestion flow.

2. **Blast-radius summary (Atlantis, server-side).** A post-plan workflow step
   parses the plan JSON locally and — only when the plan destroys/replaces
   something or touches IAM/SG/route53 — asks Gemini for a ≤8-line plain-language
   note appended to the plan comment: what breaks, what gets exposed, what to
   double-check before `atlantis apply`. Clean adds-only plans: no output, no
   API call.

## Guardrails (the part mentors should poke at)

- **AI never applies.** `atlantis apply` stays human-typed, behind the existing
  `approved + mergeable + undiverged` requirements and the conftest/OPA policy
  gate. Unchanged.
- **AI never pushes.** Every edit lands via a reviewer clicking *Apply
  suggestion* — normal commit, normal audit trail.
- **Fail-open everywhere.** Review job is `allow_failure: true`; the plan hook
  exits 0 on any error. A Gemini outage degrades to exactly the pipeline we
  have today.
- **Tamper-proof server side.** The summary script and workflow are baked into
  the Atlantis box by cloud-init, like the OPA policies — an MR cannot alter
  them.
- **Data minimisation.** CI sends the `.tf` diff + sibling `.tf` files (secrets
  live in Secrets Manager, never in code). The plan hook sends only resource
  addresses/types/actions — never attribute values, which may be sensitive.
- **Deterministic gates stay deterministic.** fmt/tflint/trivy/OPA are
  unchanged; the LLM is a reviewer, not a gate.

## Cost

`gemini-2.5-flash`: free tier covers current MR volume; paid pricing would be
well under a cent per MR + per risky plan. The risky-only filter means most
plans cost zero API calls.

## Rollout

1. Add `"gemini_api_key"` to the existing
   `procal/<group>/shared/atlantis-gitlab` secret (field, not a new secret —
   the lab-managed instance role can't get new grants). Hook reads it per-plan:
   no restart to rotate, silent no-op while absent.
2. Merge this MR — the CI-side drift review is live immediately.
3. Atlantis side: `bootstrap/atlantis` apply **replaces the instance**
   (`user_data_replace_on_change`). Either accept the ~5 min replacement, or
   live-patch the running box via SSM (drop the script, add the workflow step
   to `/etc/atlantis-repos.yaml`, write `/etc/atlantis-ai.env`,
   `systemctl restart atlantis`) and let IaC converge on the next natural
   replacement.

## Measuring whether it earns its keep

Suggestion applied-rate on drift findings, and one honest question per applied
apply: "did the blast-radius note tell you something the plan text didn't?"
Low signal after a few weeks → delete one `rules:` block and one workflow line.
Fully reversible.

## How to pitch this (Jr → Mentor talking points)

- **Demo first, argue second.** Open the planted-mistake MR, let them watch the
  finding appear and click *Apply suggestion* themselves. A working guardrail
  beats any deck.
- **Frame as a layer, not a replacement.** Nothing existing was removed or
  weakened; the LLM sits between deterministic linters (which can't reason
  across three envs) and human reviewers (who don't diff three envs per MR).
- **Lead with the failure mode, not the technology.** The pitch is "prd
  silently diverged from dev for three weeks", not "LLMs are the future".
  Mentors buy solutions to incidents they recognise.
- **Concede the weaknesses before they raise them.** Models hallucinate — which
  is why nothing is auto-applied, nothing blocks, and every suggestion is a
  diff a human approves. Trust is built by the guardrails, not the model.
- **Make it reversible and measured.** Cheap experiment, explicit metric,
  agreed kill-switch. Asking for a 4-week trial is an easy yes; asking for
  belief in AI is not.
