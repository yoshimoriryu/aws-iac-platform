# monitoring role — Molecule tests (tests only — role owned by a teammate)

Converges the role alone on a real arm64 EC2 and asserts the LGTM contract
with `verify.yml`. Same EC2-driver pattern as `ansible/roles/dora/molecule`
(see that README for prerequisites and run commands).

- AL2023 AMI, not the Ubuntu base AMI: the role is dnf-only like the real box.
- An ephemeral EBS volume stands in for the box's persistent data volume.
- No IAM on the test box: prepare.yml pre-seeds the grafana-seed marker; verify asserts the seed scaffolding, not a published secret.
- No idempotence step: inline `daemon_reload: true` reports changed every run.
