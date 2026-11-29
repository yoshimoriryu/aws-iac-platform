# Group-level shared tooling, GitOps-managed by Atlantis (peer of dev/stg/prd).
# Three standalone private EC2 boxes:
#   - monitoring (Grafana/Prometheus/Loki)
#   - sonarqube  (self-hosted code quality)
#   - runner     (self-hosted Bitbucket runner)
# All private; operator/UI access via SSM Session Manager port-forward. Software
# provisioning is out of scope here (handled by CaC) — infra only.
#
# Reconcile: the original PR was merged before `atlantis apply` ran, leaving the
# stack planned but not applied. This PR re-triggers the plan so it can be
# applied (apply BEFORE merge) to actually create the resources.

# AMI sources are per-box (TODO "pin shared tooling AMI" — a single floating
# `most_recent` AMI used to replace all three boxes on any apply after AWS
# published a new AL2023).
#
# NOTE: switching a box's AMI source replaces that box ONCE on the next apply —
# deliberate; the boxes are cattle.

# FALLBACK ONLY for monitoring + runner while their pins are empty (no creds
# were available to read the running instances' ImageId — see terraform.tfvars).
# Still floating: any apply after AWS publishes a new AL2023 replaces the
# unpinned boxes. Fill monitoring_ami_id / runner_ami_id to freeze them.
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-arm64"]
  }
  filter {
    name   = "architecture"
    values = ["arm64"]
  }
}

# SonarQube golden AMI, baked + published to SSM by the config repo's bake
# pipeline (same consumption pattern as envs/dev/apps/dora). Path mirrors
# /procal/g1/ami/dora; "procal" is literal here because secrets.tf builds its
# names the same way (no application-prefix var in the /procal/... paths).
data "aws_ssm_parameter" "sonarqube_ami" {
  name = "/procal/${var.group_name}/ami/sonarqube"
}

locals {
  monitoring_ami_id = var.monitoring_ami_id != "" ? var.monitoring_ami_id : data.aws_ami.al2023.id
  runner_ami_id     = var.runner_ami_id != "" ? var.runner_ami_id : data.aws_ami.al2023.id
  ai_ami_id         = var.ai_ami_id != "" ? var.ai_ami_id : data.aws_ami.al2023.id

  # Private boxes: no inbound, SSM-only. Egress all (software install via NAT).
  egress_all = [{
    description = "all outbound"
    ip_protocol = "-1"
    from_port   = -1
    to_port     = -1
    cidr_ipv4   = "0.0.0.0/0"
  }]
}

# ---- monitoring (grafana) ----------------------------------------------------

module "monitoring_sg" {
  source = "../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-monitoring-sg"
  description         = "Tooling box: monitoring (Grafana/Prometheus/Loki)"
  vpc_id              = var.vpc_id
  # In-VPC sources only (VPN clients arrive MASQUERADEd as the VPN box's
  # private IP) — same convention as the sonarqube SG. Grafana for humans (now
  # fronted by the internal tooling ALB, alb.tf — the ALB's in-VPC nodes are
  # covered by this same :3000 rule, so no separate from-ALB-SG rule needed);
  # the other ports receive telemetry from the Alloy agents / OTel SDKs on
  # every box, direct-to-instance via monitoring.shared.
  ingress_rules = [
    {
      description = "Grafana UI from in-VPC (incl. VPN clients)"
      ip_protocol = "tcp"
      from_port   = 3000
      to_port     = 3000
      cidr_ipv4   = var.vpc_cidr
    },
    {
      description = "VictoriaMetrics remote-write/query from in-VPC"
      ip_protocol = "tcp"
      from_port   = 9090
      to_port     = 9090
      cidr_ipv4   = var.vpc_cidr
    },
    {
      description = "Loki push/query from in-VPC"
      ip_protocol = "tcp"
      from_port   = 3100
      to_port     = 3100
      cidr_ipv4   = var.vpc_cidr
    },
    {
      description = "Tempo OTLP gRPC + HTTP from in-VPC"
      ip_protocol = "tcp"
      from_port   = 4317
      to_port     = 4318
      cidr_ipv4   = var.vpc_cidr
    }
  ]
  egress_rules = local.egress_all
  tags         = merge(local.common_tags, { Name = "${local.name}-monitoring-sg" })
}

module "monitoring" {
  source = "../../modules/aws/compute/ec2"

  instance_name      = "${local.name}-monitoring"
  ami_id             = local.monitoring_ami_id
  instance_type      = var.monitoring_instance_type
  subnet_id          = module.tooling_subnet.subnet_id
  security_group_ids = [module.monitoring_sg.security_group_id]
  # Mentor-owned learner-atlantis-role (same swap as the runner box): the
  # LearnerRoleBoundary on learner-created roles has NO cloudwatch:* allow, so
  # the Grafana CloudWatch datasource (SQS panels) can never work under
  # module.monitoring_role — that role stays defined below but unattached.
  iam_instance_profile_name = "learner-atlantis-role"

  depends_on = [aws_route.tooling_nat]
}

resource "aws_ebs_volume" "monitoring_data" {
  availability_zone = var.availability_zone
  size              = var.monitoring_data_volume_size
  type              = "gp3"
  encrypted         = true
  tags              = merge(local.common_tags, { Name = "${local.name}-monitoring-data" })
}

resource "aws_volume_attachment" "monitoring_data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.monitoring_data.id
  instance_id = module.monitoring.instance_id
}

# DNS: split-horizon — lives in the PRIVATE zone (private-zone.tf), so this
# internal name + 10.x address resolve only in-VPC / over VPN, not on the
# public internet. The public zone (var.domain_zone_id) keeps ONLY the ACM
# validation CNAMEs (alb.tf) — do not point this back at it. A record on the
# box's private IP, DELIBERATELY NOT behind the tooling ALB (unlike
# sonar.shared): every box's boot config ships telemetry to
# monitoring.shared:9090 (remote-write) and :4318 (OTLP) direct-to-instance,
# and the ALB only listens on 80/443 — flipping this record would break
# ingest fleet-wide. Humans get TLS at grafana.shared instead (alb.tf); this
# name stays for the machines. Box replacement still updates the record in
# the same apply.
resource "aws_route53_record" "monitoring" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "monitoring.${var.domain_name}"
  type    = "A"
  ttl     = 300
  records = [module.monitoring.private_ip]
}

# ---- sonarqube ---------------------------------------------------------------

module "sonarqube_sg" {
  source = "../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-sonarqube-sg"
  description         = "Tooling box: sonarqube"
  vpc_id              = var.vpc_id
  # UI/API reach: in-VPC sources only (VPN clients arrive MASQUERADEd as the
  # VPN box's private IP, so the VPC CIDR covers them) — same convention as the
  # nonprod internal ALBs. Human traffic now arrives via the internal tooling
  # ALB (alb.tf); its nodes are in-VPC, so this one rule also covers the ALB's
  # health checks + forwards to :9000 — no separate from-ALB-SG rule needed.
  ingress_rules = [{
    description = "SonarQube web/API from in-VPC (incl. VPN clients via MASQUERADE)"
    ip_protocol = "tcp"
    from_port   = 9000
    to_port     = 9000
    cidr_ipv4   = var.vpc_cidr
  }]
  egress_rules = local.egress_all
  tags         = merge(local.common_tags, { Name = "${local.name}-sonarqube-sg" })
}

module "sonarqube" {
  source = "../../modules/aws/compute/ec2"

  instance_name             = "${local.name}-sonarqube"
  ami_id                    = data.aws_ssm_parameter.sonarqube_ami.value
  instance_type             = var.sonarqube_instance_type
  subnet_id                 = module.tooling_subnet.subnet_id
  security_group_ids        = [module.sonarqube_sg.security_group_id]
  iam_instance_profile_name = module.sonarqube_role.instance_profile_name

  depends_on = [aws_route.tooling_nat]
}

# No data EBS volume for sonarqube (decision): on-box Postgres lives on the
# root volume; factory-reset on box replacement is accepted.

# DNS: split-horizon — lives in the PRIVATE zone (private-zone.tf): alias to
# the INTERNAL tooling ALB (see alb.tf), reachable only over VPN / in-VPC,
# and now the NAME also resolves only in-VPC (the public zone keeps just the
# ACM validation CNAMEs — those must stay on var.domain_zone_id in alb.tf so
# cert renewals keep working). Unlike monitoring.shared above, nothing ships
# machine traffic at this name, so it's safe behind the ALB.
resource "aws_route53_record" "sonarqube" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "sonar.${var.domain_name}"
  type    = "A"

  alias {
    name                   = module.tooling_alb.alb_dns_name
    zone_id                = module.tooling_alb.alb_zone_id
    evaluate_target_health = true
  }
}

# ---- ai ----------------------------------------------------------------------

module "ai_sg" {
  source = "../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-ai-sg"
  description         = "Tooling box: shared AI"
  vpc_id              = var.vpc_id
  ingress_rules = [{
    description = "AI HTTP API from in-VPC (incl. VPN clients via MASQUERADE)"
    ip_protocol = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_ipv4   = var.vpc_cidr
  }]
  egress_rules = local.egress_all
  tags         = merge(local.common_tags, { Name = "${local.name}-ai-sg" })
}

module "ai" {
  source = "../../modules/aws/compute/ec2"

  instance_name             = "${local.name}-ai"
  ami_id                    = local.ai_ami_id
  instance_type             = var.ai_instance_type
  subnet_id                 = module.tooling_subnet.subnet_id
  security_group_ids        = [module.ai_sg.security_group_id]
  iam_instance_profile_name = module.ai_role.instance_profile_name

  depends_on = [aws_route.tooling_nat]
}

resource "aws_ebs_volume" "ai_data" {
  availability_zone = var.availability_zone
  size              = var.ai_data_volume_size
  type              = "gp3"
  encrypted         = true
  tags              = merge(local.common_tags, { Name = "${local.name}-ai-data" })
}

resource "aws_volume_attachment" "ai_data" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.ai_data.id
  instance_id = module.ai.instance_id
}

resource "aws_route53_record" "ai" {
  zone_id = aws_route53_zone.private.zone_id
  name    = "ai.${var.domain_name}"
  type    = "A"
  ttl     = 300
  records = [module.ai.private_ip]
}

# ---- runner ------------------------------------------------------------------

module "runner_sg" {
  source = "../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-runner-sg"
  description         = "Tooling box: self-hosted Bitbucket runner"
  vpc_id              = var.vpc_id
  egress_rules        = local.egress_all
  tags                = merge(local.common_tags, { Name = "${local.name}-runner-sg" })
}

module "runner" {
  source = "../../modules/aws/compute/ec2"

  instance_name      = "${local.name}-runner"
  ami_id             = local.runner_ami_id
  instance_type      = var.runner_instance_type
  subnet_id          = module.tooling_subnet.subnet_id
  security_group_ids = [module.runner_sg.security_group_id]
  # Mentor-owned learner-atlantis-role (broad: ec2:* incl. RunInstances for t4g,
  # s3, ssm, autoscaling, secretsmanager) so CI on this runner can launch molecule
  # EC2 test instances + run deploys. It is a SUPERSET of the scoped runner_role
  # (which stays defined below but is no longer attached to the box).
  iam_instance_profile_name = "learner-atlantis-role"

  # Self-register as a Bitbucket runner at boot. Reads OAuth creds from the
  # runner-token secret via the instance profile (never in state). Changing this
  # replaces the box (user_data change) — fine for a disposable tooling box.
  user_data = templatefile("${path.module}/templates/runner-user-data.sh.tftpl", {
    region    = var.region
    secret_id = aws_secretsmanager_secret.runner_token.name
  })

  # hop=3 so pipeline step CONTAINERS on this box can reach IMDSv2 and use the
  # runner instance profile for AWS auth (no OIDC / no static keys). VERIFIED
  # LIVE: hop 2 fails, hop 3 works — the docker bridge adds 2 hops from the
  # step container to IMDS.
  metadata_hop_limit = 3

  depends_on = [aws_route.tooling_nat]
}
