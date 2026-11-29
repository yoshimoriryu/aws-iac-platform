# dora role — Molecule tests

Verifies the `dora` role builds a correct **deps-only** golden image: service
user, app dir, baked boot logic, rendered systemd unit + migrate helper, and the
**enable-but-do-not-start** contract. Converges `python` + `dora` (same order as
`ansible/playbooks/dora.yml`) on a **real arm64 EC2** launched from the hardened
base AMI, then asserts with `verify.yml`, then terminates it.

The **EC2 driver** is used (not docker) for high fidelity: true Graviton, real
arm64 wheels, real systemd/cgroups, real cloud-init — the same substrate the
packer bake runs on.

## Prerequisites

- Python >=3.10 (molecule 26 dropped 3.9) — see `ansible/molecule-requirements.txt`.
- AWS creds for account `123456789012` (`aws sso login`); region `ap-southeast-3`.
- Collections: `amazon.aws`, `community.crypto` (install per the requirements header).

## Run

```sh
# from repo root, venv created per molecule-requirements.txt
export PATH="$PWD/.molvenv/bin:$PATH"
export AWS_DEFAULT_REGION=ap-southeast-3
cd ansible/roles/dora
molecule test                          # create -> converge -> verify -> destroy
molecule converge && molecule verify   # iterate on a LIVE box
molecule destroy                       # ALWAYS tear down when done
```

`molecule test` always tears the instance down (even on failure). If you use
`converge`/`verify` to iterate, remember to `molecule destroy` — a live box costs
money. Instances are tagged `ManagedBy=molecule` / `Name=molecule-dora-test`, so
strays are easy to find:
`aws ec2 describe-instances --filters Name=tag:ManagedBy,Values=molecule`.

## Launch config (`molecule.yml`)

- `image` — base AMI, pinned inline (refresh from SSM `/procal/g1/ami/base` after
  a base re-bake; molecule interpolation has no `${VAR:-default}` so it's not
  env-defaulted).
- `instance_type: t4g.small` — **arm64**, must match the Graviton base AMI.
- `vpc_subnet_id` — `procal-g1-public-3a` (public, auto-assigns a public IP so
  molecule can SSH in; the private/ALB subnets are unreachable without the
  not-yet-built VPN box).
- `ssh_user: ubuntu` — the AMI's existing cloud user, to avoid any CIS sshd
  `AllowUsers` restriction a fresh cloud-init user might hit.

## What it asserts (`verify.yml`)

- `procal` user is a **no-login system account**; `procal` group exists.
- `/opt/procal-dora` is a `0755` dir owned by `procal`.
- **No app payload is baked** (`.venv`, `app/`, `seed.py` absent) — pulled from
  S3 at boot, not in the AMI.
- `procal-dora-boot.sh` is present + `0755`; both unit files are `0644`.
- `procal-dora.service` renders correctly: `User=/Group=procal`, `--port 80`,
  the uvicorn `.venv` ExecStart, `Requires=procal-dora-boot.service`, EnvironmentFile.
- `procal-dora-migrate` runs `alembic upgrade head` + `seed.py` in the app dir.
- **Both units are `enabled` but NOT `active`** — the core deps-only contract
  (they come up on the next real boot once an artifact exists).

## Notes / gotchas

- **Idempotence is enforced** (default `test_sequence`): the role reloads systemd
  via the `reload systemd` handler (notified only when a unit file changes) plus a
  `meta: flush_handlers` before enable — so a second converge is `changed=0`. Do
  NOT reintroduce inline `daemon_reload: true` on the enable tasks; it reports
  `changed` unconditionally and breaks idempotence.
- **`/opt/procal-dora` is not literally empty in the AMI**: `create_home: true`
  on the `procal` user seeds `/etc/skel` dotfiles there. Harmless — the boot
  oneshot wipes `${APP_ROOT}/*` + `.[!.]*` before extracting. (The role comment
  and docs say "stays EMPTY" — that's the *payload* intent, not literal.)
- **`create.yml`/`destroy.yml`/`prepare.yml` are vendored** from the molecule ec2
  driver. `create.yml` + `destroy.yml` carry a local patch: two `assert` conditionals
  were made boolean (`... | length > 0`) because ansible-core >=2.19 strict
  conditionals reject a bare truthy string. Re-apply if you re-sync from the plugin.
- **`ANSIBLE_ROLES_PATH`** in `molecule.yml` points at `${MOLECULE_PROJECT_DIRECTORY}/..`
  (the repo `roles/` dir) so the sibling `python` role resolves during converge.
