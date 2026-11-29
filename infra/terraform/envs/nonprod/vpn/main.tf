# Shared VPN/bastion for reaching the internal dev/stg ALBs from outside the VPC.
# The box is provisioned bare here; WireGuard + routing config is applied via
# Ansible (Cycle-3 CaC) over SSM, so there is no inline user_data.
data "terraform_remote_state" "foundation" {
  backend = "s3"
  config = {
    bucket = "procal-g1-dev-tfstate"
    key    = "shared/terraform.tfstate"
    region = var.region
  }
}

data "aws_ami" "ubuntu" {
  most_recent = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-resolute-26.04-arm64-server-20260421"]
  }

  owners = ["099720109477"]
}

locals {
  name = "${var.application}-${var.group_name}-vpn"
  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "vpn_security_group" {
  source = "../../../modules/aws/networking/security_group"

  security_group_name = "${local.name}-sg"
  description         = "VPN/bastion: VPN port from anywhere, SSH from admins"
  vpc_id              = data.terraform_remote_state.foundation.outputs.vpc_id

  ingress_rules = concat(
    [
      {
        description = "OpenVPN"
        ip_protocol = "udp"
        from_port   = var.vpn_port
        to_port     = var.vpn_port
        cidr_ipv4   = "0.0.0.0/0"
      }
    ],
    [
      for cidr in var.admin_cidrs : {
        description = "SSH from admin"
        ip_protocol = "tcp"
        from_port   = 22
        to_port     = 22
        cidr_ipv4   = cidr
      }
    ]
  )

  egress_rules = [
    {
      description = "Allow all outbound"
      ip_protocol = "-1"
      from_port   = -1
      to_port     = -1
      cidr_ipv4   = "0.0.0.0/0"
    }
  ]

  tags = local.tags
}

module "vpn_role" {
  source = "../../../modules/aws/security/iam_role"

  role_name               = "${local.name}-role-1"
  role_description        = "VPN/bastion instance role (SSM access for Ansible)"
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

  tags = local.tags
}

# AWS-managed policies are blocked by LearnerDenyPolicy-Ch1, so use a
# customer-managed policy with the SSM Session Manager actions (same set as the
# env ssm-core policy) — Ansible reaches this box over SSM.
module "vpn_ssm_policy" {
  source = "../../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-ssm-core-1"
  policy_description = "SSM Session Manager access for the VPN/bastion"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ssm:UpdateInstanceInformation", "ssm:ListAssociations", "ssm:ListInstanceAssociations"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel"
        ]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ec2messages:AcknowledgeMessage",
          "ec2messages:DeleteMessage",
          "ec2messages:FailMessage",
          "ec2messages:GetEndpoint",
          "ec2messages:GetMessages",
          "ec2messages:SendReply"
        ]
        Resource = "*"
      }
    ]
  })

  tags = local.tags
}

module "attach_vpn_ssm" {
  source = "../../../modules/aws/security/iam_attachment"

  role_name  = module.vpn_role.role_name
  policy_arn = module.vpn_ssm_policy.policy_arn
}

# Client .ovpn profile published by the box after provisioning. Container only
# (same reasoning as the shared runner-token secret): the value — which embeds
# the client private key — is written by the box itself, never via git/state.
resource "aws_secretsmanager_secret" "vpn_client_ovpn" {
  name        = "procal/${var.group_name}/${var.environment}/vpn-client-ovpn"
  description = "OpenVPN client profile (.ovpn, inline certs), written by the VPN box after Ansible provisioning"
  tags        = local.tags
}

# Provisioning-time needs of the box beyond SSM core:
# - PutSecretValue: publish the generated .ovpn to the container above.
# - S3 rw on a scratch prefix: the ansible aws_ssm connection plugin transfers
#   files through S3 (controller <-> instance) during provisioning runs.
module "vpn_provision_policy" {
  source = "../../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-provision-1"
  policy_description = "VPN box provisioning: publish client profile + ansible-over-SSM file transfer"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "PublishClientProfile"
        Effect   = "Allow"
        Action   = ["secretsmanager:PutSecretValue", "secretsmanager:DescribeSecret"]
        Resource = aws_secretsmanager_secret.vpn_client_ovpn.arn
      },
      {
        Sid      = "AnsibleSsmTransfer"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "arn:aws:s3:::procal-g1-artifacts/ssm-ansible/*"
      }
    ]
  })

  tags = local.tags
}

module "attach_vpn_provision" {
  source = "../../../modules/aws/security/iam_attachment"

  role_name  = module.vpn_role.role_name
  policy_arn = module.vpn_provision_policy.policy_arn
}

module "vpn" {
  source = "../../../modules/aws/compute/ec2"

  instance_name               = local.name
  ami_id                      = data.aws_ami.ubuntu.id
  instance_type               = var.instance_type
  subnet_id                   = data.terraform_remote_state.foundation.outputs.public_subnet_ids[0]
  security_group_ids          = [module.vpn_security_group.security_group_id]
  iam_instance_profile_name   = module.vpn_role.instance_profile_name
  associate_public_ip_address = true
  source_dest_check           = false
}

resource "aws_eip" "vpn" {
  domain = "vpc"
  tags   = merge(local.tags, { Name = "${local.name}-eip" })
}

resource "aws_eip_association" "vpn" {
  instance_id   = module.vpn.instance_id
  allocation_id = aws_eip.vpn.id
}
