# python role — Molecule tests

Converges the role alone on a real arm64 EC2 and asserts the runtime
contract with `verify.yml`. Same EC2-driver pattern as
`ansible/roles/dora/molecule` (see that README for prerequisites and run
commands).

- Ubuntu 22.04 base AMI: the role pins jammy's native Python 3.10, which must match the prebuilt dora venv.
- Asserts NO build toolchain — the role's documented contract is a runtime-only image (wheels are prebuilt and self-contained).
- Idempotence enforced: a single apt task, 0-changed on re-converge.
