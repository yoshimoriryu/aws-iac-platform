data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    bucket = "g1-${var.environment}-terraform-state"
    key    = "${var.environment}/shared/terraform.tfstate"
    region = var.region
  }
}

data "aws_vpc" "main" {
  id = data.terraform_remote_state.shared.outputs.vpc_id
}

# DB password lives in the RDS-managed secret (shared layer); JWT is app-only.
data "aws_secretsmanager_secret_version" "rds" {
  secret_id = data.terraform_remote_state.shared.outputs.rds_master_secret_arn
}

resource "random_password" "jwt" {
  length  = 48
  special = false
}

data "aws_subnet" "subnet_1" {
  filter {
    name   = "tag:Name"
    values = ["${var.application}-${var.group_name}-${var.environment}-private-3a"]
  }
}

data "aws_subnet" "subnet_2" {
  filter {
    name   = "tag:Name"
    values = ["${var.application}-${var.group_name}-${var.environment}-private-3b"]
  }
}

data "aws_iam_policy" "artifacts_read" {
  name = "${var.application}-${var.group_name}-${var.environment}-artifacts-read-1"
}

data "aws_iam_policy" "ssm_core" {
  name = "${var.application}-${var.group_name}-${var.environment}-ssm-core-1"
}

data "aws_sqs_queue" "email" {
  name = "${var.application}-${var.group_name}-${var.environment}-email-queue"
}

# RDS endpoint read from the live DB instance by identifier (not shared's
# remote_state output) — decouples dora from shared TF state + apply-ordering;
# resolves at plan as long as the shared-layer RDS exists.
data "aws_db_instance" "dora" {
  db_instance_identifier = "${var.application}-${var.group_name}-${var.environment}-rds"
}

# Baked dora AMI id, published to SSM by the config repo's bake pipeline.
# A deliberate Atlantis apply rolls a new AMI into the ASG (instance_refresh).
# SSM-config model: this AMI is deps-only (runtime + systemd unit, NO app code).
# The app artifact is pulled from S3 by the baked boot oneshot, pinned by the
# app-pipeline-owned SSM deploy/version.
data "aws_ssm_parameter" "dora_ami" {
  name = "/procal/g1/ami/dora"
}

# TF-owned SSM config/* params the baked boot oneshot reads at first boot to
# render /etc/procal-dora.env. deploy/version is NOT here (app-pipeline owns it).
resource "aws_ssm_parameter" "dora_config" {
  for_each = {
    rds_host                 = data.aws_db_instance.dora.address
    sqs_url                  = data.aws_sqs_queue.email.url
    secret_name              = "${var.application}/${var.group_name}/${var.environment}/dora"
    maps_url                 = var.maps_url
    artifacts_bucket         = "${var.application}-${var.group_name}-artifacts"
    bootstrap_admin_email    = var.bootstrap_admin_email
    bootstrap_admin_name     = var.bootstrap_admin_name
    bootstrap_pm_email       = var.bootstrap_pm_email
    bootstrap_pm_name        = var.bootstrap_pm_name
    bootstrap_approver_email = var.bootstrap_approver_email
    bootstrap_approver_name  = var.bootstrap_approver_name
  }

  name  = "/procal/g1/${var.environment}/dora/config/${each.key}"
  type  = "String"
  value = each.value

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "dora"
  }
}

# Cross-service discovery: publish dora's internal ALB DNS so peer services
# (maps) can look it up at boot without a TF-state coupling.
resource "aws_ssm_parameter" "dora_alb_dns" {
  name  = "/procal/g1/${var.environment}/dora/alb_dns"
  type  = "String"
  value = module.dora_alb.alb_dns_name

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "dora"
  }
}

module "dora_security_group" {
  source = "../../../../modules/aws/networking/security_group"

  security_group_name = "${var.application}-${var.group_name}-${var.environment}-dora-sg"
  description         = "Security group for app server"
  vpc_id              = data.aws_vpc.main.id

  ingress_rules = [
    {
      description = "HTTP from within VPC (internal ALB)"
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
      cidr_ipv4   = data.aws_vpc.main.cidr_block
    },
    {
      description = "HTTPS from within VPC (internal ALB)"
      ip_protocol = "tcp"
      from_port   = 443
      to_port     = 443
      cidr_ipv4   = data.aws_vpc.main.cidr_block
    }
  ]

  egress_rules = [
    {
      description = "Allow all outbound"
      ip_protocol = "-1"
      from_port   = -1
      to_port     = -1
      cidr_ipv4   = "0.0.0.0/0"
    }
  ]

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "dora_role" {
  source = "../../../../modules/aws/security/iam_role"

  role_name               = "${var.application}-${var.group_name}-${var.environment}-dora-role-1"
  role_description        = "IAM role for app server EC2 instance"
  permission_boundary_arn = var.permission_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "dora_policy" {
  source     = "../../../../modules/aws/security/iam_policy"
  depends_on = [module.dora_secret]

  policy_name        = "${var.application}-${var.group_name}-${var.environment}-dora-policy-1"
  policy_description = "Access to Secret Manager, SQS, and SSM dora config/deploy params"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadDoraSecret"
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = module.dora_secret.secret_arn
      },
      {
        Sid    = "PublishEmailQueue"
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = data.aws_sqs_queue.email.arn
      },
      {
        # SSM-config model: the baked boot oneshot reads config/* (and the
        # app-pipeline-owned deploy/version) from SSM under this env's dora prefix.
        Sid    = "ReadDoraSsmParams"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:aws:ssm:*:*:parameter/procal/g1/${var.environment}/dora/*"
      }
    ]
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "attach_dora_artifacts_read_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.dora_role.role_name
  policy_arn = data.aws_iam_policy.artifacts_read.arn
}

module "attach_dora_ssm_core_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.dora_role.role_name
  policy_arn = data.aws_iam_policy.ssm_core.arn
}

module "attach_dora_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.dora_role.role_name
  policy_arn = module.dora_policy.policy_arn
}

module "dora_secret" {
  source = "../../../../modules/aws/security/secrets_manager"

  secret_name = "${var.application}/${var.group_name}/${var.environment}/dora"
  description = "Secrets for Dora service"
  # 0 = delete immediately on destroy (no 7-30 day window), so a rebuild can
  # reuse the same secret name without a "scheduled for deletion" clash.
  recovery_window_in_days = 0

  secret_string = jsonencode({
    DB_PASSWORD = jsondecode(data.aws_secretsmanager_secret_version.rds.secret_string)["password"]
    JWT_SECRET  = random_password.jwt.result
  })

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "dora"
  }
}

module "dora_target_group" {
  source = "../../../../modules/aws/networking/target_group"

  target_group_name = "${var.application}-${var.group_name}-${var.environment}-dora-tg"
  port              = 80
  protocol          = "HTTP"
  vpc_id            = data.aws_vpc.main.id
  target_type       = "instance"
  target_ids        = []

  health_check_path     = "/health"
  health_check_matcher  = "200"
  health_check_interval = 30
  health_check_timeout  = 5
  healthy_threshold     = 3
  unhealthy_threshold   = 3

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "dora_alb" {
  source = "../../../../modules/aws/networking/alb"

  alb_name = "${var.application}-${var.group_name}-${var.environment}-dora-alb"
  # Backend API: internal-only (private IPs), reached in-VPC (e.g. by maps).
  internal           = true
  security_group_ids = [module.dora_security_group.security_group_id]
  subnet_ids = [
    data.aws_subnet.subnet_1.id,
    data.aws_subnet.subnet_2.id,
  ]

  enable_deletion_protection = false
  enable_http2               = true
  idle_timeout               = 60
  access_logs_enabled        = false

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "dora_http_listener" {
  source = "../../../../modules/aws/networking/alb_listener_http"

  alb_arn             = module.dora_alb.alb_arn
  default_action_type = "forward"
  target_group_arn    = module.dora_target_group.target_group_arn

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

# TLS for the friendly hostname. The legacy group1-procal-* cert (previously a
# tfvar) does NOT cover dora.<zone> and its SANs live in the parent zone we
# can't write to — so issue + DNS-validate a cert in our own zone instead.
resource "aws_acm_certificate" "dora" {
  domain_name       = "dora.${var.domain_name}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "dora"
  }
}

resource "aws_route53_record" "dora_cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.dora.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      type   = dvo.resource_record_type
      record = dvo.resource_record_value
    }
  }

  zone_id = var.domain_zone_id
  name    = each.value.name
  type    = each.value.type
  ttl     = 60
  records = [each.value.record]
}

resource "aws_acm_certificate_validation" "dora" {
  certificate_arn         = aws_acm_certificate.dora.arn
  validation_record_fqdns = [for r in aws_route53_record.dora_cert_validation : r.fqdn]
}

module "dora_https_listener" {
  source = "../../../../modules/aws/networking/alb_listener_https"

  alb_arn          = module.dora_alb.alb_arn
  certificate_arn  = aws_acm_certificate_validation.dora.certificate_arn
  target_group_arn = module.dora_target_group.target_group_arn

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "dora_launch_template" {
  source = "../../../../modules/aws/compute/launch_template"

  launch_template_name     = "${var.application}-${var.group_name}-${var.environment}-dora-lt-1"
  description              = "Launch template for dora server"
  ami_id                   = data.aws_ssm_parameter.dora_ami.value
  instance_type            = var.instance_type
  security_group_ids       = [module.dora_security_group.security_group_id]
  iam_instance_profile_arn = module.dora_role.instance_profile_arn
  volume_size              = 8
  volume_type              = "gp3"
  enable_monitoring        = false

  # SSM-config model: the AMI bakes a systemd oneshot that at boot reads the
  # instance's Environment tag via IMDS, fetches config from SSM
  # /procal/g1/<env>/dora/config/*, pulls the pinned artifact, and starts the
  # service. No user_data needed here anymore.
  #
  # instance_metadata_tags=enabled exposes instance tags via IMDS so the boot
  # script can read the Environment tag with NO IAM. Rest is IMDSv2.
  metadata_options = {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  # default_tags do NOT propagate to ASG-launched instances, so set the full
  # governance tag set explicitly here (covers instance + volume). The
  # Environment tag here is also what the boot oneshot reads via IMDS.
  tags = {
    Name        = "${var.application}-${var.group_name}-${var.environment}-dora"
    Environment = var.environment
    Application = var.application
    Group       = var.group_name
    Owner       = "Ch3-Group1"
    ManagedBy   = "terraform"
  }
}

module "dora_asg" {
  source = "../../../../modules/aws/compute/asg"

  asg_name                 = "${var.application}-${var.group_name}-${var.environment}-dora-asg"
  min_size                 = var.asg_min_size
  max_size                 = var.asg_max_size
  desired_capacity         = var.asg_desired_capacity
  enable_scheduled_scaling = var.enable_asg_schedule
  subnet_ids = [
    data.aws_subnet.subnet_1.id,
    data.aws_subnet.subnet_2.id,
  ]
  target_group_arns         = [module.dora_target_group.target_group_arn]
  health_check_type         = "ELB"
  health_check_grace_period = 300
  launch_template_id        = module.dora_launch_template.launch_template_id
  launch_template_version   = module.dora_launch_template.launch_template_latest_version

  tags = {
    Environment = var.environment
    Application = var.application
    # ASGs do NOT receive provider default_tags (provider limitation) — Owner
    # must be explicit here or the ASG resource itself is unowned (lab
    # tooling/IAM conditions key on Owner). Instances are covered separately
    # by the launch template's tag_specifications.
    Owner = "Ch3-Group1"
  }
}

# Split-horizon DNS: the VPC-associated PRIVATE zone (owned by envs/shared —
# see private-zone.tf there) that now holds the internal service records.
# Deliberately NOT wired through var.domain_zone_id: that var keeps pointing
# at the PUBLIC zone, which the ACM validation CNAMEs above still require
# (ACM validates/renews via public DNS).
data "aws_route53_zone" "private" {
  name         = "procal-g1.example.com" # group apex — one private zone for all envs
  private_zone = true
}

# DNS alias -> this env's internal dora ALB (resolves to private IPs).
# Mirrors dev/stg dora (prd records live on the apex zone, no "prd." infix).
# Split-horizon: dora is INTERNAL even in prd, so its record lives in the
# PRIVATE zone and stops resolving publicly — unlike prd maps, which is a
# public app and stays in the public zone.
module "dora_dns" {
  source = "../../../../modules/aws/networking/route53"

  zone_id      = data.aws_route53_zone.private.zone_id
  record_name  = "dora.${var.domain_name}"
  alb_dns_name = module.dora_alb.alb_dns_name
  alb_zone_id  = module.dora_alb.alb_zone_id
}
