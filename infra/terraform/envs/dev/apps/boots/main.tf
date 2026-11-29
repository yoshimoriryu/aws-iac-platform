# Env network/IAM/subnets come from this env's shared layer.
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

data "aws_iam_policy" "ssm_core" {
  name = "${var.application}-${var.group_name}-${var.environment}-ssm-core-1"
}

# boots consumes this queue (dora publishes to it).
data "aws_sqs_queue" "email" {
  name = "${var.application}-${var.group_name}-${var.environment}-email-queue"
}

# Needed to scope the SES identity ARN in the boots IAM policy below.
data "aws_caller_identity" "current" {}

# Deps-only golden AMI published by Packer (procal-config-1). Single, env-agnostic
# — the app version is pinned per-env at /procal/g1/<env>/boots/deploy/version.
data "aws_ssm_parameter" "boots_ami" {
  name = "${var.ami_ssm_prefix}/boots"
}

# Shared S3-artifact read policy (boot oneshot pulls the binary from S3 at boot).
data "aws_iam_policy" "artifacts_read" {
  name = "${var.application}-${var.group_name}-${var.environment}-artifacts-read-1"
}

# NOTE: the launch template pins the AMI id at APPLY time (the SSM data source
# is read by terraform, not by the ASG) — after any boots AMI rebake, re-apply
# this project so instance refreshes pick up the new AMI.
# Last roll: ami-0123456789abcdef0 (alloy wired to LGTM: metrics + journald->Loki).
# Non-secret runtime config the boot oneshot reads at boot. deploy/version is NOT
# here — it is pinned out-of-band by the deploy runbook (build-once, promote).
resource "aws_ssm_parameter" "boots_config" {
  for_each = {
    sqs_url            = data.aws_sqs_queue.email.url
    maps_url           = "https://maps.${var.domain_name}"
    artifacts_bucket   = "${var.application}-${var.group_name}-artifacts"
    email_from_address = var.email_from_address
    email_from_name    = var.email_from_name
    # OTel: metrics -> VictoriaMetrics (OTLP path), traces -> Tempo. Empty
    # would disable telemetry in the app; monitoring.shared resolves publicly
    # but routes in-VPC only.
    otel_metrics_endpoint = "http://monitoring.shared.procal-g1.example.com:9090/opentelemetry/v1/metrics"
    otel_traces_endpoint  = "http://monitoring.shared.procal-g1.example.com:4318/v1/traces"
  }

  name  = "/procal/g1/${var.environment}/boots/config/${each.key}"
  type  = "String"
  value = each.value

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "boots"
  }
}

module "boots_security_group" {
  source = "../../../../modules/aws/networking/security_group"

  security_group_name = "${var.application}-${var.group_name}-${var.environment}-boots-sg"
  description         = "Security group for boots email worker (egress only)"
  vpc_id              = data.aws_vpc.main.id

  # No inbound: boots is headless (polls SQS, sends via SES API). Outbound only.
  ingress_rules = []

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

module "boots_role" {
  source = "../../../../modules/aws/security/iam_role"

  role_name               = "${var.application}-${var.group_name}-${var.environment}-boots-role-1"
  role_description        = "IAM role for boots email worker EC2 instance"
  permission_boundary_arn = var.permission_boundary_arn

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ec2.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "boots_policy" {
  source = "../../../../modules/aws/security/iam_policy"

  policy_name        = "${var.application}-${var.group_name}-${var.environment}-boots-policy-1"
  policy_description = "Send email via SES + consume email queue"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SendEmailViaSes"
        Effect = "Allow"
        Action = ["ses:SendEmail", "ses:SendRawEmail"]
        # procal.example.com is the actual verified SES DOMAIN identity
        # (confirmed live via `aws sesv2 list-email-identities --region
        # ap-southeast-1`) — intentionally NOT var.domain_name (which is
        # "<env>.procal-g1.example.com" and is not SES-verified). SES is
        # only usable in ap-southeast-1 in this account, not the app's default
        # ap-southeast-3.
        Resource = "arn:aws:ses:ap-southeast-1:${data.aws_caller_identity.current.account_id}:identity/procal.example.com"
      },
      {
        Sid    = "ConsumeEmailQueue"
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = data.aws_sqs_queue.email.arn
      },
      {
        Sid    = "ReadBootsSsmParams"
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:aws:ssm:*:*:parameter/procal/g1/${var.environment}/boots/*"
      }
    ]
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "attach_boots_artifacts_read_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.boots_role.role_name
  policy_arn = data.aws_iam_policy.artifacts_read.arn
}

module "attach_boots_ssm_core_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.boots_role.role_name
  policy_arn = data.aws_iam_policy.ssm_core.arn
}

module "attach_boots_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.boots_role.role_name
  policy_arn = module.boots_policy.policy_arn
}

module "boots_launch_template" {
  source = "../../../../modules/aws/compute/launch_template"

  launch_template_name     = "${var.application}-${var.group_name}-${var.environment}-boots-lt-1"
  description              = "Launch template for boots email worker"
  ami_id                   = nonsensitive(data.aws_ssm_parameter.boots_ami.value)
  instance_type            = var.instance_type
  security_group_ids       = [module.boots_security_group.security_group_id]
  iam_instance_profile_arn = module.boots_role.instance_profile_arn
  volume_size              = 8
  volume_type              = "gp3"
  enable_monitoring        = false

  # Boot logic is baked into the AMI (pull-at-boot) — no user_data. Enable instance
  # metadata tags so the boot oneshot can read the Environment tag via IMDS.
  metadata_options = {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  # default_tags do NOT propagate to ASG-launched instances; set them explicitly.
  # The Environment tag here is what the boot oneshot reads via IMDS.
  tags = {
    Name        = "${var.application}-${var.group_name}-${var.environment}-boots"
    Environment = var.environment
    Application = var.application
    Group       = var.group_name
    Owner       = "Ch3-Group1"
    ManagedBy   = "terraform"
  }
}

module "boots_asg" {
  source = "../../../../modules/aws/compute/asg"

  asg_name         = "${var.application}-${var.group_name}-${var.environment}-boots-asg"
  min_size         = var.asg_min_size
  max_size         = var.asg_max_size
  desired_capacity = var.asg_desired_capacity
  subnet_ids = [
    data.aws_subnet.subnet_1.id,
    data.aws_subnet.subnet_2.id,
  ]

  # No ALB: boots serves no traffic. Health = EC2 instance status only.
  target_group_arns         = []
  health_check_type         = "EC2"
  health_check_grace_period = 120
  # Single instance: allow the lone box to be replaced during refresh (worker,
  # brief gap OK — SQS messages wait in the queue).
  min_healthy_percentage  = 0
  launch_template_id      = module.boots_launch_template.launch_template_id
  launch_template_version = module.boots_launch_template.launch_template_latest_version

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
