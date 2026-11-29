# procal-infra

Infrastructure-as-code and cloud topology for **Procal** (Project Cost Calculator). This repo holds the shared AWS infrastructure that the four service repos (`dora`, `maps`, `boots`, `diego`) deploy onto.

For the cross-service architecture overview see [`ARCHITECTURE.md`](./docs/ARCHITECTURE.md).

## AWS services used

### Compute

- **Amazon Elastic Compute Cloud** — virtual machines running `maps`, `dora`, and `boots` binaries directly under `systemd`.
- **AWS Systems Manager** — Session Manager (shell access without SSH), Patch Manager (OS updates), Run Command (push deploys), Parameter Store (non-secret config).

### Storage

- **Amazon Simple Storage Service** — build artifact bucket (Next.js tarball, Python virtualenv tarball, Go binary).

### Database

- **Amazon Relational Database Service** — managed PostgreSQL for `dora`.

### Messaging

- **Amazon Simple Queue Service** — email-event queue (`dora` publishes, `boots` consumes) plus Dead Letter Queue for poison messages.

### Email

- **Amazon Simple Email Service** — `boots` sends via the SES API (`sesv2.SendEmail`), authenticated through its instance IAM role.

### Secrets and config

- **AWS Secrets Manager** — JWT signing key, database password. (`boots` needs no secret — SES auth is IAM-role only.)

### Networking

- **Amazon Virtual Private Cloud** — private network for all resources.
- **Subnets** — public (load balancers) plus private (instances, database).
- **Security Groups** — instance-level firewall rules.
- **NAT Gateway** — lets private-subnet instances reach Simple Queue Service, Secrets Manager, Simple Email Service.
- **Virtual Private Cloud Endpoints** *(optional)* — private routes to Simple Storage Service, Simple Queue Service, Secrets Manager. Cheaper than routing through NAT Gateway.
- **Elastic Load Balancing — Application Load Balancer** (×2) — one public for `maps` at `procal.example.com`, one internal for `dora`.

### Domain and TLS

- **Amazon Route 53** — hosted zone for `example.com`, DNS records for the `procal` subdomain plus Simple Email Service DKIM records.
- **AWS Certificate Manager** — TLS certificate for the public Application Load Balancer.

### Identity and permissions

- **AWS Identity and Access Management** — instance profiles per service:
  - `dora`: publish to Simple Queue Service, read from Secrets Manager.
  - `boots`: receive and delete from Simple Queue Service, read from Secrets Manager, send through Simple Email Service.
  - All services: write to CloudWatch Logs, read artifacts from Simple Storage Service.

## Service summary

| # | Service |
|---|---------|
| 1 | Amazon Elastic Compute Cloud |
| 2 | AWS Systems Manager |
| 3 | Amazon Simple Storage Service |
| 4 | Amazon Relational Database Service |
| 5 | Amazon Simple Queue Service |
| 6 | Amazon Simple Email Service |
| 7 | AWS Secrets Manager |
| 8 | Amazon Virtual Private Cloud |
| 9 | Elastic Load Balancing (Application Load Balancer) |
| 10 | Amazon Route 53 |
| 11 | AWS Certificate Manager |
| 12 | AWS Identity and Access Management |

## On-instance file architecture

Minimum layout per service on each Amazon Elastic Compute Cloud instance. Secrets are fetched at process startup from AWS Secrets Manager via the instance profile — no `.env` files on disk.

### `dora`

```
/opt/procal-dora/
├── app/
├── alembic/
├── alembic.ini
├── seed.py
├── requirements.txt
└── venv/

/etc/systemd/system/procal-dora.service
```

### `maps`

```
/opt/procal-maps/
├── server.js
├── .next/
│   ├── standalone/
│   └── static/
├── public/
└── package.json

/etc/systemd/system/procal-maps.service
```

### `boots`

```
/opt/procal-boots/boots

/etc/systemd/system/procal-boots.service
```

Contact developer for feedback