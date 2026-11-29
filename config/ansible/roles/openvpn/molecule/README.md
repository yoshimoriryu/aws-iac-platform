# openvpn role — Molecule tests (tests only — role owned by a teammate)

Converges the role alone on a real arm64 EC2 and asserts the VPN server
contract with `verify.yml`. Same EC2-driver pattern as
`ansible/roles/dora/molecule` (see that README for prerequisites and run
commands); extra collection needed: `ansible.posix` (the role uses `ansible.posix.sysctl`).

- Ubuntu 22.04 base AMI: the role is apt-only like the real vpn box.
- No IAM on the test box: prepare.yml pre-creates a placeholder `user1.ovpn` + the
  `creates:` publish marker (must stay in sync with `openvpn_clients` in defaults); verify
  asserts the generator scaffolding, not a published profile.
- No idempotence step: inline `daemon_reload: true` reports changed every run.
