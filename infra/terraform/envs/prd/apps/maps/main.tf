data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    bucket = "g1-${var.environment}-terraform-state"
    key    = "${var.environment}/shared/terraform.tfstate"
    region = var.region
  }
}

# Public subnets (shared foundation) host the internet-facing prd maps ALB.
data "terraform_remote_state" "foundation" {
  backend = "s3"
  config = {
    bucket = "procal-g1-dev-tfstate"
    key    = "shared/terraform.tfstate"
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

# AMI id is SSM-owned (published by procal-config packer). Reading via data source
# so `terraform apply` picks up whatever the latest published AMI is at plan time.
data "aws_ssm_parameter" "maps_ami" {
  name = "/procal/g1/ami/maps"
}

# TF-owned maps config namespace. Only artifacts_bucket lives here — dora ALB
# DNS is read directly from dora's own /procal/g1/${env}/dora/alb_dns at boot.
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

# Public-facing ALB: TLS terminates here, plain-HTTP redirect to HTTPS.
module "maps_alb_security_group" {
  source = "../../../../modules/aws/networking/security_group"

  security_group_name = "${var.application}-${var.group_name}-${var.environment}-maps-alb-sg"
  description         = "Security group for maps public ALB (443 + 80 redirect)"
  vpc_id              = data.aws_vpc.main.id

  ingress_rules = [
    {
      description = "HTTPS from internet"
      ip_protocol = "tcp"
      from_port   = 443
      to_port     = 443
      cidr_ipv4   = "0.0.0.0/0"
    },
    {
      description = "HTTP from internet (redirect to HTTPS at listener)"
      ip_protocol = "tcp"
      from_port   = 80
      to_port     = 80
      cidr_ipv4   = "0.0.0.0/0"
    }
  ]

  egress_rules = [
    {
      description = "Forward to instances (all outbound within VPC)"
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

# Backend instances: only ALB can reach them, only on the app port.
module "maps_security_group" {
  source = "../../../../modules/aws/networking/security_group"

  security_group_name = "${var.application}-${var.group_name}-${var.environment}-maps-sg"
  description         = "Security group for app server"
  vpc_id              = data.aws_vpc.main.id

  ingress_rules = [
    {
      description                  = "Maps app port (npm start binds :5173) from ALB"
      ip_protocol                  = "tcp"
      from_port                    = 5173
      to_port                      = 5173
      referenced_security_group_id = module.maps_alb_security_group.security_group_id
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

  target_group_name = "${var.application}-${var.group_name}-${var.environment}-maps-tg"
  port              = 5173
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

module "maps_alb" {
  source = "../../../../modules/aws/networking/alb"

  alb_name           = "${var.application}-${var.group_name}-${var.environment}-maps-alb"
  internal           = false
  security_group_ids = [module.maps_alb_security_group.security_group_id]
  # Internet-facing: live in the shared public subnets (route to IGW).
  subnet_ids = data.terraform_remote_state.foundation.outputs.public_subnet_ids

  enable_deletion_protection = false
  enable_http2               = true
  idle_timeout               = 60
  access_logs_enabled        = false

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

# :80 never serves content — 301 to HTTPS so TLS is the only path to the app
# (matches the ALB SG comment: "HTTP from internet (redirect to HTTPS at listener)").
module "maps_http_listener" {
  source = "../../../../modules/aws/networking/alb_listener_http"

  alb_arn             = module.maps_alb.alb_arn
  default_action_type = "redirect"

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

# TLS for the friendly hostname. The legacy group1-procal-* cert (previously a
# tfvar) does NOT cover maps.<zone> and its SANs live in the parent zone we
# can't write to — so issue + DNS-validate a cert in our own zone instead.
resource "aws_acm_certificate" "maps" {
  domain_name       = "maps.${var.domain_name}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Environment = var.environment
    Application = var.application
    Service     = "maps"
  }
}

resource "aws_route53_record" "maps_cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.maps.domain_validation_options : dvo.domain_name => {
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

resource "aws_acm_certificate_validation" "maps" {
  certificate_arn         = aws_acm_certificate.maps.arn
  validation_record_fqdns = [for r in aws_route53_record.maps_cert_validation : r.fqdn]
}

module "maps_https_listener" {
  source = "../../../../modules/aws/networking/alb_listener_https"

  alb_arn = module.maps_alb.alb_arn
  # Via the validation resource (not the cert directly) so the listener only
  # gets the ARN after ACM has actually issued the cert.
  certificate_arn  = aws_acm_certificate_validation.maps.certificate_arn
  target_group_arn = module.maps_target_group.target_group_arn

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

module "maps_dns" {
  source = "../../../../modules/aws/networking/route53"

  zone_id      = var.domain_zone_id
  record_name  = "maps.${var.domain_name}"
  alb_dns_name = module.maps_alb.alb_dns_name
  alb_zone_id  = module.maps_alb.alb_zone_id
}
# The private split-horizon zone SHADOWS the whole domain for in-VPC clients —
# names it doesn't hold return NXDOMAIN (no fallthrough to the public zone).
# So the public maps record must ALSO exist in the private zone or in-VPC
# callers can't resolve prd maps at all. Same alias target: the public ALB
# (in-VPC clients egress to it via NAT).
data "aws_route53_zone" "private" {
  name         = "procal-g1.example.com"
  private_zone = true
}

module "maps_private_dns" {
  source = "../../../../modules/aws/networking/route53"

  zone_id      = data.aws_route53_zone.private.zone_id
  record_name  = "maps.${var.domain_name}"
  alb_dns_name = module.maps_alb.alb_dns_name
  alb_zone_id  = module.maps_alb.alb_zone_id
}
