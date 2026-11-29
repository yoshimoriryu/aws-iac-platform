# Network — VPC endpoints (NAT removed)

Private EC2s reach AWS services **only through VPC endpoints** (PrivateLink) — traffic stays inside the VPC, no NAT, no internet egress. VPN instance kept for admin access; internal ALB for ingress; RDS is in-VPC.

```mermaid
flowchart LR
    admin["Admin"] --> igw["Internet Gateway"]

    subgraph AWS["AWS services (reached via PrivateLink)"]
        sqs["SQS"]
        sm["Secrets Manager"]
        ssm["SSM + ssmmessages + ec2messages"]
        ses["SES email-smtp"]
        s3["S3"]
    end

    subgraph VPC["VPC 172.31.0.0/16 — NO NAT"]
        subgraph PUB["Public subnet"]
            vpn["VPN instance"]
            alb["Internal ALB"]
        end
        subgraph EP["VPC Endpoints"]
            ifc["Interface endpoints (ENIs)"]
            gw["S3 Gateway endpoint"]
        end
        subgraph TOOL["Private subnet — tooling"]
            graf["Grafana"]
            sonar["SonarQube"]
            run["Bitbucket Runner"]
        end
        subgraph AZA["Private subnet — Staging AZ-a"]
            ma["maps"] --> da["dora"] --> ba["boots"]
            rdsa[("RDS")]
        end
        subgraph AZB["Private subnet — Staging AZ-b"]
            mb["maps"] --> dbb["dora"] --> bbb["boots"]
            rdsb[("RDS standby")]
        end
    end

    igw --> vpn
    vpn -. admin access .-> ma
    vpn -. admin access .-> mb
    alb --> ma
    alb --> mb
    da --> rdsa
    dbb --> rdsa

    da -- "private DNS, local route" --> ifc
    ba --> ifc
    dbb --> ifc
    bbb --> ifc
    graf --> ifc

    ifc -- PrivateLink --> sqs
    ifc --> sm
    ifc --> ssm
    ifc --> ses
    da -- "S3 route" --> gw
    gw --> s3
```

**Reading the graph**

- **No NAT / no IGW path for app traffic.** Private EC2s talk to AWS only via the endpoints; nothing leaves the VPC.
- **Interface endpoints** (`sqs`, `secretsmanager`, `ssm`, `ssmmessages`, `ec2messages`, `email-smtp`) = ENIs with private IPs in the subnets; **private DNS** rewrites each service hostname to the ENI; routing stays `local`.
- **S3** = Gateway endpoint (route-table entry, free) — used for artifact pulls.
- **RDS** is in-VPC (subnet + SG), no endpoint needed.
- **VPN instance** kept in the public subnet for admin/SSH-free access; **internal ALB** fronts `maps`.
- **Gotcha:** endpoints cover AWS only — no PyPI/npm/apt/GitHub. Bake runtimes + tooling into a **golden AMI** (or a temporary build-time NAT).
- Diagram shows Staging (AZ-a / AZ-b); dev + prd follow the same shape in their own subnets.
