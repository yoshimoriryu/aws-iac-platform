# AI review on Terraform MRs

Every merge request that touches `*.tf` gets an automatic LLM review. The
`ai-review` job sends the MR diff to Gemini and posts findings back as MR
comments. When the model has a concrete fix, the comment carries a GitLab
**suggestion block**: the reviewer clicks *Apply suggestion* and GitLab commits
the change to the MR branch — the AI edits code, but only through a human click.

## How it works

```
MR touches *.tf
  └─ ai-review job (allow_failure: true)
       1. git diff <MR base>..HEAD -- '*.tf'          (max 80 KB)
       2. POST to Gemini (gemini-2.5-flash, JSON schema output:
          file / line / severity / problem / replacement)
       3. per finding: positioned MR discussion with ```suggestion``` block
          (falls back to a plain note if the line is not in the diff)
```

Scope of the review prompt: security (open SGs, missing encryption, broad IAM,
secrets in code), correctness (bad references, missing create_before_destroy,
floating pins), procal-g1 conventions (naming, tags, variables), cost, and
**env drift**: when the MR touches `terraform/envs/{dev,stg,prd}/…`, the job
attaches the sibling envs' version of the same files as extra context, and the
model flags accidental divergence (security posture, tags, module versions,
pins) while ignoring expected per-env differences (sizing, counts, CIDRs).
Each finding carries a category (`security|correctness|convention|cost|drift`)
shown in the comment. Formatting is explicitly excluded —
`terraform fmt`/`tflint`/`trivy` remain the deterministic gates.

See [AI-INTEGRATION.md](AI-INTEGRATION.md) for the overall proposal, the
Atlantis blast-radius summary hook, and the mentor pitch.

## Guardrails (why this is safe)

- **Advisory only.** The job cannot push commits and never fails the pipeline
  (`allow_failure: true`). A Gemini outage changes nothing about the gate chain.
- **Human in the loop.** Every edit lands via a reviewer clicking *Apply
  suggestion* — same audit trail as any commit, author = the reviewer.
- **Atlantis still owns apply.** validate → tflint → trivy → Atlantis
  plan/apply-before-merge are untouched. The AI adds a layer, replaces nothing.
- **No secrets leave the repo.** Only the `*.tf` diff is sent; secrets live in
  Secrets Manager, never in code, so they cannot appear in the prompt.
- **Bounded cost.** `gemini-2.5-flash` free tier covers our MR volume; a paid
  key would still cost well under a cent per MR.

## Setup

Group CI/CD variables (Settings → CI/CD → Variables, both **Masked**):

| Variable | Value |
|---|---|
| `GEMINI_API_KEY` | key from https://aistudio.google.com/apikey |
| `GITLAB_API_TOKEN` | fine-grained PAT, `api` scope (posting MR discussions needs it; the Code-only push token cannot) |

Optional: `GEMINI_MODEL` to override the default `gemini-2.5-flash`.

## Measuring whether it earns its keep

Suggestions are visible MR events — track applied vs. resolved-without-apply.
Low acceptance rate after a few weeks → turn the job off; it is one `rules:`
block. The experiment is cheap and fully reversible.
