# Env network/IAM/subnets come from this env's shared layer.
data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    bucket = "g1-${var.environment}-terraform-state"
    key    = "${var.environment}/shared/terraform.tfstate"
    region = var.region
  }
}

# Shared internal maps ALB (dev+stg) lives in the nonprod layer; we only attach
# a host-based forward rule + a DNS alias to it.
data "terraform_remote_state" "maps_alb" {
  backend = "s3"
  config = {
    bucket = "procal-g1-dev-tfstate"
    key    = "nonprod/maps-alb/terraform.tfstate"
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

data "aws_iam_policy" "artifacts_read" {
  name = "${var.application}-${var.group_name}-${var.environment}-artifacts-read-1"
}

data "aws_iam_policy" "ssm_core" {
  name = "${var.application}-${var.group_name}-${var.environment}-ssm-core-1"
}

# AMI id is SSM-owned (published by procal-config packer) — same wiring as prd.
data "aws_ssm_parameter" "maps_ami" {
  name = "/procal/g1/ami/maps"
}

# TF-owned maps config namespace (read by the baked boot oneshot).
resource "aws_ssm_parameter" "maps_config" {
  for_each = {
    artifacts_bucket = "${var.application}-${var.group_name}-artifacts"
  }

  name  = "/procal/g1/${var.environment}/maps/config/${each.key}"
  type  = "String"
  value = each.value

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "maps"
  }
}

module "maps_security_group" {
  source = "../../../../modules/aws/networking/security_group"

  security_group_name = "${var.application}-${var.group_name}-${var.environment}-maps-sg"
  description         = "Security group for maps app server (traffic from shared ALB)"
  vpc_id              = data.aws_vpc.main.id

  ingress_rules = [
    {
      description = "Maps app port (npm start binds :5173) from within VPC (shared ALB)"
      ip_protocol = "tcp"
      from_port   = 5173
      to_port     = 5173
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

module "maps_role" {
  source = "../../../../modules/aws/security/iam_role"

  role_name               = "${var.application}-${var.group_name}-${var.environment}-maps-role-1"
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

module "attach_maps_artifacts_read_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.maps_role.role_name
  policy_arn = data.aws_iam_policy.artifacts_read.arn
}

module "attach_maps_ssm_core_policy" {
  source = "../../../../modules/aws/security/iam_attachment"

  role_name  = module.maps_role.role_name
  policy_arn = data.aws_iam_policy.ssm_core.arn
}

module "maps_target_group" {
  source = "../../../../modules/aws/networking/target_group"

  # -2 suffix: the port change forces TG replacement, and a same-name replace
  # deadlocks (delete blocked by the listener rule / ASG). A new name lets TF
  # create-then-swap-then-destroy.
  target_group_name = "${var.application}-${var.group_name}-${var.environment}-maps-tg-2"
  # The maps AMI has no nginx — the app itself serves on 5173 (same as prd).
  port        = 5173
  protocol    = "HTTP"
  vpc_id      = data.aws_vpc.main.id
  target_type = "instance"
  target_ids  = []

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

# Host-based forward rule on the shared maps ALB HTTPS listener.
module "maps_listener_rule" {
  source = "../../../../modules/aws/networking/alb_listener_rule"

  listener_arn     = data.terraform_remote_state.maps_alb.outputs.https_listener_arn
  priority         = var.listener_rule_priority
  target_group_arn = module.maps_target_group.target_group_arn
  host_headers     = ["maps.${var.domain_name}"]

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "maps_launch_template" {
  source = "../../../../modules/aws/compute/launch_template"

  launch_template_name     = "${var.application}-${var.group_name}-${var.environment}-maps-lt-1"
  description              = "Launch template for maps server"
  ami_id                   = data.aws_ssm_parameter.maps_ami.value
  instance_type            = var.instance_type
  security_group_ids       = [module.maps_security_group.security_group_id]
  iam_instance_profile_arn = module.maps_role.instance_profile_arn
  volume_size              = 8
  volume_type              = "gp3"
  enable_monitoring        = false

  # instance_metadata_tags=enabled exposes instance tags via IMDS so the boot
  # oneshot can read the Environment tag with no IAM. IMDSv2 (http_tokens=required).
  metadata_options = {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  # default_tags do NOT propagate to ASG-launched instances, so set the full
  # governance tag set explicitly here (covers instance + volume).
  tags = {
    Name        = "${var.application}-${var.group_name}-${var.environment}-maps"
    Environment = var.environment
    Application = var.application
    Group       = var.group_name
    Owner       = "Ch3-Group1"
    ManagedBy   = "terraform"
  }
}

module "maps_asg" {
  source = "../../../../modules/aws/compute/asg"

  asg_name                 = "${var.application}-${var.group_name}-${var.environment}-maps-asg"
  min_size                 = var.asg_min_size
  max_size                 = var.asg_max_size
  desired_capacity         = var.asg_desired_capacity
  enable_scheduled_scaling = var.enable_asg_schedule
  subnet_ids = [
    data.aws_subnet.subnet_1.id,
    data.aws_subnet.subnet_2.id,
  ]
  target_group_arns         = [module.maps_target_group.target_group_arn]
  health_check_type         = "ELB"
  health_check_grace_period = 300
  launch_template_id        = module.maps_launch_template.launch_template_id
  launch_template_version   = module.maps_launch_template.launch_template_latest_version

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
# at the PUBLIC zone, which other stacks still need for ACM validation CNAMEs.
data "aws_route53_zone" "private" {
  name         = "procal-g1.example.com" # group apex — one private zone for all envs
  private_zone = true
}

# DNS alias -> shared maps ALB (resolves to the ALB's private IPs).
# Split-horizon: record lives in the PRIVATE zone so this internal name stops
# resolving publicly (public zone keeps only validation CNAMEs / public apps).
module "maps_dns" {
  source = "../../../../modules/aws/networking/route53"

  zone_id      = data.aws_route53_zone.private.zone_id
  record_name  = "maps.${var.domain_name}"
  alb_dns_name = data.terraform_remote_state.maps_alb.outputs.alb_dns_name
  alb_zone_id  = data.terraform_remote_state.maps_alb.outputs.alb_zone_id
}
