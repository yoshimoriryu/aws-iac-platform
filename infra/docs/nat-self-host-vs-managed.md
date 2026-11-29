# NAT: self-hosted instance vs AWS-managed Gateway

**Status:** for team discussion (Group g1, Challenge 3).
**Context:** Procal runs in a mentor-managed default VPC (`ap-southeast-3`). Private subnets (dev/stg/prd + tooling) need outbound internet for SQS / SES / Secrets Manager / SSM / package pulls. A **shared NAT already exists across the 10 cohort groups**. This note weighs running **our own NAT instance** instead.

## Comparison

| | **NAT instance** (self-host on EC2) | **NAT Gateway** (AWS-managed) |
|---|---|---|
| Fixed cost | `t4g.nano`/`micro` ≈ **$3–7/mo** | ≈ **$32–37/mo** (Jakarta) |
| Data cost | normal EC2 egress only — **no per-GB NAT fee** | **+ $0.045/GB processed** |
| HA / failover | none by default — instance dies = private subnets lose egress; you build failover | AZ-resilient, managed |
| Throughput | capped by instance size + PPS | auto-scales to ~100 Gbps |
| Maintenance | we patch / secure / monitor it | zero |
| Control | full — iptables, SNAT, double as bastion, port-forward | none (black box) |
| Learning value | high (routing, SNAT, source/dest-check) | low |

## Self-hosted — pros

- **Cheap:** ~$7/mo vs ~$35/mo, and avoids the $0.045/GB data-processing tax.
- **Control + learning:** manage SNAT/iptables, reuse as a bastion, custom routes. Fits the learning goal.
- **Ready-made AMI:** [`fck-nat`](https://github.com/AndrewGuenther/fck-nat) — purpose-built cheap NAT instance (auto source/dest-check handling, failover hooks). Don't hand-roll iptables.

## Self-hosted — cons

- **No HA** — a single instance is a single point of failure; private-subnet egress drops if it dies. Failover = ASG(min/max 1) + ENI/route reattach script, which you maintain.
- **We own it** — patching, security (it sits in a public subnet, internet-facing), monitoring.
- **Throughput ceiling** on small instances; bursty egress can saturate a `nano`.

## Managed Gateway — pros / cons

- **Pro:** fully managed, AZ-resilient, auto-scaling, zero maintenance, secure by default.
- **Con:** cost — hourly + $0.045/GB. Adds up fast for chatty egress.

## Recommendation

- This is a **mock / learning / cost-sensitive, non-prod** setup → a **self-hosted NAT instance (`fck-nat`, `t4g.nano`)** is a reasonable, educational, pennies-level choice. Accept **no-HA** for the mock (don't over-build failover).
- **But** a shared NAT already exists at $0 to us — if it's usable for our subnet routes, **just use it** and skip running our own. Self-hosting only earns its keep if (a) the shared NAT isn't usable, or (b) learning NAT is an explicit goal.
- **Regardless of choice:** add **VPC endpoints** for S3 / SQS / Secrets Manager / SSM — they bypass NAT entirely and cut both data cost and NAT load.

## If we self-host

- Name: `procal-g1-shared-nat-1` · `t4g.nano` · public subnet · source/dest-check **disabled**.
- Private subnet route tables: `0.0.0.0/0 → eni-<nat-instance>`.
- Tags per convention (`Owner=Ch3-Group1`, `Team=g1`, `Environment=shared`, `Tier=tooling`, …).
- Cost delta vs using the shared NAT: **~+$7/mo**.

## Open decisions for the team

1. Is the **shared NAT usable** for our private subnet routes? (if yes, simplest = use it, do nothing)
2. If self-hosting — **accept no-HA** for the mock, or build failover?
3. Adopt **VPC endpoints** for S3/SQS/Secrets/SSM either way?
