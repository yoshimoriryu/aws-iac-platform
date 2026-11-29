# procal-config-1

Config-as-code (CaC) repo for **Procal g1**: Packer templates + Ansible roles that bake the
service AMIs consumed by `../procal-infra-1` (Terraform/Atlantis). Region `ap-southeast-3`,
account `123456789012`, arm64/Graviton throughout.

## AMIs and SSM parameters

Each bake publishes its resulting AMI id to SSM Parameter Store for Terraform to read:

| AMI   | Purpose                                        | SSM parameter            |
|-------|------------------------------------------------|--------------------------|
| base  | Ubuntu 22.04 golden image (CIS L1 hardened)    | `/procal/g1/ami/base`    |
| dora  | dora FastAPI service (deps-only, on base)      | `/procal/g1/ami/dora`    |
| maps  | maps service (deps-only, on base)              | `/procal/g1/ami/maps`    |
| boots | boots Go email worker (deps-only, on base)     | `/procal/g1/ami/boots`   |

## Deps-only, pull-at-boot

Service AMIs bake only runtime dependencies, systemd units, and boot logic — **app code is
never baked**. At boot a baked oneshot reads the pinned version from SSM and pulls the
artifact from S3, so code deploys are an instance refresh, not a rebake.

## Baking

CI (`.gitlab-ci.yml` and the `Jenkinsfile`) runs the bakes — base auto-builds on `main` when its inputs
change; `build-dora`/`build-maps`/`build-boots` are custom pipelines. Locally:

```sh
cd packer
packer init .
packer build -only='base.*' .                                # golden base
packer build -only='dora.*' -var ssm_prefix=/procal/g1/ami . # likewise maps.* / boots.*
```

The deploy model is SSM-config with build-once promotion dev→stg→prd; see
`../infra` for how the AMIs are consumed.

## Base AMI: full vs incremental bake

The golden base AMI has two build paths:

| | Full (`custom: build-base`) | Incremental (`custom: build-base-incremental`) |
|---|---|---|
| Source | upstream Ubuntu 22.04 | current `/procal/g1/ami/base` |
| Ansible | all layers | `--skip-tags hardening` (CIS/AIDE already baked) |
| Duration | ~80 min | ~10–15 min |
| Auto-trigger | hardening/CIS/requirements/packer changes on `main` | other `roles/common` + base playbook changes |
| AMI tags | `BuildType=full` | `BuildType=incremental` + `SourceAMI=<parent>` (lineage) |

Rules:
- **Weekly full rebake** (Bitbucket → Pipelines → Schedules → `custom: build-base`)
  resets incremental layering and refreshes the AIDE database.
- Known trade-off: files changed by an incremental bake are flagged by AIDE
  integrity checks until the next full bake (accepted; see weekly schedule).
- Downstream chain is unchanged either way: new base → rebake service AMIs →
  `atlantis apply` the boots/dora/maps stacks (launch templates pin the AMI at
  apply time) → instance refresh.
