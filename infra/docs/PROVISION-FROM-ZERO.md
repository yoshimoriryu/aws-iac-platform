# Provision From Zero

Moved. Canonical runbook lives at the workspace root — `../../PROVISION-FROM-ZERO.md`
(`Challenge/3/PROVISION-FROM-ZERO.md`) — because the flow spans all three repo tiers:

**procal-infra-1** (Terraform + Atlantis) → **procal-config-1** (Packer/Ansible AMIs) →
**app repos** (dora / maps / boots pipelines).

Phases: 1 state buckets → 2 network foundation → 3 Atlantis + Bitbucket wiring →
4 shared tooling/runner → 5 AMI bakes → 6 per-env infra (nonprod → shared → apps) →
7 app artifacts + deploy → 8 hygiene. Known gaps G1–G6 documented inline there.

Note: the workspace root is not a git repo. If this runbook should ship with the repo,
copy it back here and delete the root copy instead.
