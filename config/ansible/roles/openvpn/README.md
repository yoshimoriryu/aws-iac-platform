# openvpn role

Split-tunnel OpenVPN server for the `procal-g1-vpn` box so laptops can reach
internal services (SonarQube, internal ALBs, RDS) without SSM port-forwards.
Clients route **only** the VPC CIDR (10.1.0.0/20) through the tunnel.

## Design

- EC-key PKI (easy-rsa, prime256v1), `tls-crypt` handshake protection.
- MASQUERADE to the VPC: client traffic arrives with the box's own VPC IP, so
  every existing "from in-VPC" SG rule already covers VPN clients.
- The client profile (`laptop.ovpn`, inline certs) is published ONLY to
  Secrets Manager `procal/g1/shared/vpn-client-ovpn` — never to git.

## Prereqs (once)

`procal-infra-1` project `nonprod-vpn` applied (SG udp/1194, EIP, secret
container + box IAM: `PutSecretValue` on the secret, S3 rw on
`procal-g1-artifacts/ssm-ansible/*`).

## Provision (normal path — pipeline)

Bitbucket → procal-config-1 → Pipelines → Run pipeline → `custom: provision-vpn`.
The step bundles this role to S3 and the box applies it to itself over SSM.
Idempotent — safe to re-run (cert rotation, config change, box replacement).

Fetch YOUR profile afterwards (the secret is a JSON map, one .ovpn per person):

```bash
aws secretsmanager get-secret-value --secret-id procal/g1/shared/vpn-client-ovpn \
  --query SecretString --output text --region ap-southeast-3 | jq -r .user1 > user1.ovpn
```

Clients: see `openvpn_clients` in defaults. Add a name + re-run provision-vpn
to onboard someone; revoke one person with `./easyrsa revoke <name>` +
`./easyrsa gen-crl` on the box (then add `crl-verify` to server.conf).

## Provision fallback (from a laptop with AWS creds)

```bash
# 1. bundle the role + playbook and stage it on S3
cd procal-config-1
tar czf /tmp/vpn-bundle.tgz ansible/roles/openvpn ansible/playbooks/vpn.yml
aws s3 cp /tmp/vpn-bundle.tgz s3://procal-g1-artifacts/ssm-ansible/vpn-bundle.tgz

# 2. box pulls the bundle and runs ansible on itself (no SSH)
aws ssm send-command --instance-ids <vpn-instance-id> \
  --document-name AWS-RunShellScript --region ap-southeast-3 \
  --parameters 'commands=[
    "export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -yq ansible awscli",
    "aws s3 cp s3://procal-g1-artifacts/ssm-ansible/vpn-bundle.tgz /tmp/vpn-bundle.tgz",
    "mkdir -p /opt/vpn-cac && tar xzf /tmp/vpn-bundle.tgz -C /opt/vpn-cac",
    "cd /opt/vpn-cac && ANSIBLE_ROLES_PATH=/opt/vpn-cac/ansible/roles ansible-playbook -i localhost, -c local ansible/playbooks/vpn.yml"
  ]'

# 3. fetch the client profile and import it into your VPN app
aws secretsmanager get-secret-value --secret-id procal/g1/shared/vpn-client-ovpn \
  --query SecretString --output text --region ap-southeast-3 > laptop.ovpn
```

Import `laptop.ovpn` into Tunnelblick / OpenVPN Connect, connect, then open
http://sonar.shared.procal-g1.example.com:9000 — no port-forward.

## Cert rotation / new client

Remove `/etc/openvpn/client/laptop.ovpn` on the box (the `creates:` marker)
and re-run step 2, or issue extra clients with
`./easyrsa build-client-full <name> nopass` + re-run the generator.
