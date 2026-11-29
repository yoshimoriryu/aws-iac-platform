# sonarqube role — Molecule tests

Asserts the sonarqube role's bake contract on a real arm64 EC2 (t4g.small from
the hardened base AMI — the EC2 driver, not docker, for real Graviton/systemd
fidelity). Nothing may run at bake: a 2GB box cannot run SonarQube, so verify
checks all units are enabled but not active, and version pins are duplicated
from `defaults/main.yaml` so drift fails the test.

Run (AWS creds, `AWS_DEFAULT_REGION=ap-southeast-3`, venv per
`ansible/molecule-requirements.txt`): `cd ansible/roles/sonarqube && molecule test`
— it always destroys the instance, even on failure, so a paid EC2 never leaks.
