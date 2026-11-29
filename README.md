# aws-iac-platform

[![CI](https://github.com/yoshimoriryu/aws-iac-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/yoshimoriryu/aws-iac-platform/actions/workflows/ci.yml)

Infrastructure and configuration code for a small multi-service platform on AWS. Terraform builds the network, load balancers, databases, queues and IAM. Packer and Ansible bake hardened machine images that run the services. Environments (dev, stg, prd) share the same modules and differ only in their variables.

It was built as a three-person team project in a DevOps training programme (June to July 2026). The application was a cost-estimate tool with four services: a Python API, a Next.js web UI, a Go email worker and an iOS app. The application code is not in this repository.

## Layout

| Path | What it holds |
|---|---|
| `infra/terraform/modules/` | Reusable AWS modules: networking, compute, database, messaging, security. Several have `terraform test` files. |
| `infra/terraform/envs/` | One root module per environment and application (dev, stg, prd, shared, nonprod). |
| `infra/bootstrap/` | The Atlantis (pull-request driven Terraform) host and its supporting network. |
| `infra/docs/` | Architecture, workflow, deployment and runbook notes. |
| `config/packer/` | Packer templates that bake a CIS-hardened base image and one image per service. |
| `config/ansible/` | Ansible roles and playbooks used by those bakes. `UBUNTU22-CIS` is the vendored upstream role, kept with its licence. |

## How to read it

1. [`infra/docs/ARCHITECTURE.md`](infra/docs/ARCHITECTURE.md) for what runs where.
2. [`infra/docs/WORKFLOW.md`](infra/docs/WORKFLOW.md) for how a change moves from pull request to apply.
3. [`infra/README.md`](infra/README.md) and [`config/README.md`](config/README.md) for the details of each half.

## Team

Built with my teammates Muhammad Billie Elian and Muhammad Azhar Tawakkal. We worked on concepts over tools, and split the work to finish on time; each of us could rebuild the whole platform.

My own work was mostly in the Terraform environments and the Atlantis bootstrap, plus the Ansible roles in the config half and the GitLab pipelines.

## History and placeholders

This code was imported from two private repositories (357 and 194 commits on the main branches, June to July 2026) as a single commit. Everything that identified the original environment has been replaced:

- AWS account IDs, resource IDs and addresses are placeholders such as `123456789012` and `vpc-0123456789abcdef0`.
- Hostnames use `example.com`.
- Real `terraform.tfvars` files are not committed; each environment has a `terraform.tfvars.example` to copy.

Treat the code as reference material, not something that applies as-is.

`infra/.gitlab-ci.yml`, `config/.gitlab-ci.yml` and `config/Jenkinsfile` are the original pipelines, left as they were apart from the scrubbing. They show the real deploy flow but do not run here.

## CI on GitHub

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs static checks only, on every push and pull request:

- `terraform fmt -check`, then `terraform init -backend=false` and `terraform validate` in every directory that contains `.tf` files.
- `ansible-lint` on the playbooks and first-party roles, using the `min` profile, which checks that everything parses and resolves. The style rules (naming, `no-changed-when`, variable prefixes and similar) fail on code written before this CI existed, so they are skipped and not fixed here. The vendored CIS role is not linted.
- `gitleaks` over the full git history. Two known false positives are allowlisted in [`.gitleaks.toml`](.gitleaks.toml): SonarQube's documented factory default login, and a placeholder password in a mock-provider test.

No job needs AWS credentials.
