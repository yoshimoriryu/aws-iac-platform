module "subnet_1" {
  source = "../../../modules/aws/networking/subnet"

  subnet_name         = "${var.application}-${var.group_name}-${var.environment}-private-3a"
  vpc_id              = local.vpc_id
  internet_gateway_id = local.igw_id
  subnet_cidr         = var.subnet_cidr_1
  availability_zone   = var.availability_zone_1
  create_igw_route    = false
}

module "subnet_2" {
  source = "../../../modules/aws/networking/subnet"

  subnet_name         = "${var.application}-${var.group_name}-${var.environment}-private-3b"
  vpc_id              = local.vpc_id
  internet_gateway_id = local.igw_id
  subnet_cidr         = var.subnet_cidr_2
  availability_zone   = var.availability_zone_2
  create_igw_route    = false
}

# Network foundation (VPC, IGW, single shared NAT) comes from the root shared layer.
data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    bucket = "procal-g1-dev-tfstate"
    key    = "shared/terraform.tfstate"
    region = var.region
  }
}

locals {
  vpc_id = data.terraform_remote_state.shared.outputs.vpc_id
  igw_id = data.terraform_remote_state.shared.outputs.internet_gateway_id
  nat_id = data.terraform_remote_state.shared.outputs.nat_gateway_id
}

resource "aws_route" "private_nat" {
  for_each = {
    subnet_1 = module.subnet_1.route_table_id
    subnet_2 = module.subnet_2.route_table_id
  }

  route_table_id         = each.value
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = local.nat_id
}

module "sqs_email_queue" {
  source = "../../../modules/aws/messaging/sqs"

  queue_name                    = "${var.application}-${var.group_name}-${var.environment}-email"
  visibility_timeout_seconds    = var.sqs_visibility_timeout_seconds
  message_retention_seconds     = var.sqs_message_retention_seconds
  dlq_message_retention_seconds = var.sqs_dlq_message_retention_seconds
  max_receive_count             = var.sqs_max_receive_count

  tags = {
    Application = var.application
    Group       = var.group_name
    Environment = var.environment
  }
}

module "ssm_core_policy" {
  source = "../../../modules/aws/security/iam_policy"

  policy_name        = "${var.application}-${var.group_name}-${var.environment}-ssm-core-1"
  policy_description = "Allows access to SSM parameters"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssm:UpdateInstanceInformation",
          "ssm:ListAssociations",
          "ssm:ListInstanceAssociations"
        ]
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
      },
      {
        Effect = "Allow"
        Action = [
          "ssm:GetParameter",
          "ssm:GetParameters",
          "ssm:GetParametersByPath"
        ]
        Resource = "arn:aws:ssm:ap-southeast-3:123456789012:parameter/procal/g1/*"
      }
    ]
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "artifacts_read_policy" {
  source = "../../../modules/aws/security/iam_policy"

  policy_name        = "${var.application}-${var.group_name}-${var.environment}-artifacts-read-1"
  policy_description = "Allows access to S3 artifacts"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "s3:GetObject"
        Resource = [
          "arn:aws:s3:::${var.artifacts_bucket}/*",
          "arn:aws:s3:::procal-g1-artifacts/*"
        ]
      }
    ]
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "rds_security_group" {
  source = "../../../modules/aws/networking/security_group"

  security_group_name = "${var.application}-${var.group_name}-${var.environment}-rds-sg"
  description         = "Security group for RDS instance"
  vpc_id              = local.vpc_id

  ingress_rules = [
    {
      description = "Allow PostgreSQL from private subnets"
      ip_protocol = "tcp"
      from_port   = 5432
      to_port     = 5432
      cidr_ipv4   = var.vpc_cidr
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

module "rds" {
  source = "../../../modules/aws/database/rds"

  identifier             = "${var.application}-${var.group_name}-${var.environment}-rds"
  subnet_group_name      = "${var.application}-${var.group_name}-${var.environment}-rds-subnet-group"
  subnet_ids             = [module.subnet_1.subnet_id, module.subnet_2.subnet_id]
  parameter_group_name   = "${var.application}-${var.group_name}-${var.environment}-rds-pg"
  parameter_group_family = var.rds_parameter_group_family
  parameters             = var.rds_parameters

  engine         = var.rds_engine
  engine_version = var.rds_engine_version
  instance_class = var.rds_instance_class

  allocated_storage = var.rds_allocated_storage
  storage_type      = "gp3"

  db_name  = var.rds_db_name
  username = var.rds_username
  # static TF-owned password — RDS-managed weekly rotation outpaced the
  # apply-time copies apps consume (2026-07-07 dev outage)
  manage_master_user_password = false
  password                    = random_password.rds_master.result
  security_group_ids          = [module.rds_security_group.security_group_id]

  multi_az                  = var.rds_multi_az
  deletion_protection       = false
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.final_snapshot_identifier

  backup_retention_period = var.rds_backup_retention_period
  backup_window           = "03:00-04:00"
  maintenance_window      = "Mon:04:00-Mon:05:00"

  tags = {
    Environment = var.environment
    Application = var.application
  }
}

resource "random_password" "rds_master" {
  length  = 32
  special = false # URL-reserved chars break DATABASE_URL rendering on app boxes
}

module "rds_master_secret" {
  source = "../../../modules/aws/security/secrets_manager"

  secret_name             = "${var.application}/${var.group_name}/${var.environment}/rds-master"
  description             = "RDS master credentials (TF-owned, rotation disabled by design)"
  recovery_window_in_days = 0 # reuse same secret name without deletion clash

  secret_string = jsonencode({
    username = var.rds_username
    password = random_password.rds_master.result
  })

  tags = {
    Environment = var.environment
    Application = var.application
  }
}
