# Instance roles for the three tooling boxes. Each iam_role module also creates
# the matching instance profile. All roles carry LearnerRoleBoundary-Ch1 (the
# only boundary LearnerDenyPolicy-Ch1 permits on iam:CreateRole).

locals {
  name = "${var.application}-${var.group_name}-${var.environment}"

  ec2_assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })

  common_tags = {
    Application = var.application
    Group       = var.group_name
    Environment = var.environment
  }
}

# Shared SSM-core policy — lets us reach the private boxes via Session Manager
# (start-session / port-forward) without any inbound SG rules.
module "ssm_core_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-ssm-core-1"
  policy_description = "SSM agent core actions for the tooling boxes"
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
      }
    ]
  })

  tags = local.common_tags
}

# ---- monitoring (grafana) ----------------------------------------------------

module "monitoring_role" {
  source = "../../modules/aws/security/iam_role"

  role_name               = "${local.name}-monitoring-role"
  role_description        = "Instance role for the monitoring (Grafana) box"
  assume_role_policy      = local.ec2_assume_role_policy
  permission_boundary_arn = var.permission_boundary_arn
  tags                    = local.common_tags
}

module "monitoring_ssm_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.monitoring_role.role_name
  policy_arn = module.ssm_core_policy.policy_arn
}

# Monitoring box provisioning + runtime needs beyond SSM core:
# - grafana secret: box seeds its own admin credentials at first provision
#   (Put), reads them back on re-runs (Get/Describe) — same model as sonarqube.
# - S3 read on the ssm-ansible scratch prefix: the box pulls the CaC bundle
#   there during `provision-monitoring` runs.
# - CloudWatch/SQS read: the Grafana CloudWatch datasource queries SQS metrics
#   (queue depth / age of oldest message) for the boots dashboards.
module "monitoring_provision_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-monitoring-provision-1"
  policy_description = "Monitoring box: grafana secret seed, CaC bundle read, CloudWatch datasource"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "SeedGrafanaSecret"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:PutSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = "${aws_secretsmanager_secret.grafana.arn}*"
      },
      {
        Sid      = "CacBundleRead"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "arn:aws:s3:::procal-g1-artifacts/ssm-ansible/*"
      },
      {
        Sid    = "CloudWatchDatasourceRead"
        Effect = "Allow"
        Action = [
          "cloudwatch:GetMetricData",
          "cloudwatch:ListMetrics",
          "cloudwatch:DescribeAlarms",
          "ec2:DescribeInstances",
          "ec2:DescribeRegions",
          "tag:GetResources"
        ]
        Resource = "*"
      }
    ]
  })

  tags = local.common_tags
}

module "monitoring_provision_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.monitoring_role.role_name
  policy_arn = module.monitoring_provision_policy.policy_arn
}

# ---- sonarqube ---------------------------------------------------------------

module "sonarqube_role" {
  source = "../../modules/aws/security/iam_role"

  role_name               = "${local.name}-sonarqube-role"
  role_description        = "Instance role for the sonarqube box"
  assume_role_policy      = local.ec2_assume_role_policy
  permission_boundary_arn = var.permission_boundary_arn
  tags                    = local.common_tags
}

module "sonarqube_ssm_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.sonarqube_role.role_name
  policy_arn = module.ssm_core_policy.policy_arn
}

# Sonarqube seeds its own credentials secret at first boot (Put), then reads it
# back on later boots (Get/Describe).
module "sonarqube_secret_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-sonarqube-secret-1"
  policy_description = "Seed + read the sonarqube credentials secret"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "secretsmanager:GetSecretValue",
        "secretsmanager:PutSecretValue",
        "secretsmanager:DescribeSecret"
      ]
      Resource = "${aws_secretsmanager_secret.sonarqube.arn}*"
    }]
  })

  tags = local.common_tags
}

module "sonarqube_secret_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.sonarqube_role.role_name
  policy_arn = module.sonarqube_secret_policy.policy_arn
}

# ---- ai ----------------------------------------------------------------------

module "ai_role" {
  source = "../../modules/aws/security/iam_role"

  role_name               = "${local.name}-ai-role"
  role_description        = "Instance role for the shared AI box"
  assume_role_policy      = local.ec2_assume_role_policy
  permission_boundary_arn = var.permission_boundary_arn
  tags                    = local.common_tags
}

module "ai_ssm_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.ai_role.role_name
  policy_arn = module.ssm_core_policy.policy_arn
}

# ---- runner (self-hosted Bitbucket runner) -----------------------------------

module "runner_role" {
  source = "../../modules/aws/security/iam_role"

  role_name               = "${local.name}-runner-role"
  role_description        = "Instance role for the self-hosted runner box"
  assume_role_policy      = local.ec2_assume_role_policy
  permission_boundary_arn = var.permission_boundary_arn
  tags                    = local.common_tags
}

module "runner_ssm_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.runner_role.role_name
  policy_arn = module.ssm_core_policy.policy_arn
}

# Runner also reads its registration-token secret.
module "runner_secret_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-runner-secret-1"
  policy_description = "Read the runner registration-token secret"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = "${aws_secretsmanager_secret.runner_token.arn}*"
    }]
  })

  tags = local.common_tags
}

module "runner_secret_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.runner_role.role_name
  policy_arn = module.runner_secret_policy.policy_arn
}

# CI deploy perms for pipelines running on this self-hosted runner (used via the
# instance profile / IMDS — no OIDC, since learner-atlantis-role is mentor-owned).
# Scoped to dora's artifact path + deploy pointer + the dora ASGs.
module "runner_ci_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-runner-ci-1"
  policy_description = "CI deploy perms (dora + boots: artifact upload + version pin + ASG refresh) for the shared runner"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "PutAppArtifact"
        Effect = "Allow"
        Action = "s3:PutObject"
        Resource = [
          "arn:aws:s3:::procal-g1-artifacts/dora/*",
          "arn:aws:s3:::procal-g1-artifacts/boots/*",
          "arn:aws:s3:::procal-g1-artifacts/maps/*"
        ]
      },
      {
        Sid    = "PinAppDeployVersion"
        Effect = "Allow"
        Action = "ssm:PutParameter"
        Resource = [
          "arn:aws:ssm:*:*:parameter/procal/g1/*/dora/deploy/*",
          "arn:aws:ssm:*:*:parameter/procal/g1/*/boots/deploy/*",
          "arn:aws:ssm:*:*:parameter/procal/g1/*/maps/deploy/*"
        ]
      },
      {
        Sid      = "RollDoraFleet"
        Effect   = "Allow"
        Action   = "autoscaling:StartInstanceRefresh"
        Resource = "*" # ASG-refresh has no useful resource scoping in this account
      },
      {
        Sid      = "RunDoraMigrateOnBox"
        Effect   = "Allow"
        Action   = ["ssm:SendCommand", "ssm:GetCommandInvocation"]
        Resource = "*" # procal-dora-migrate: automated + verified on every deploy
      },
      {
        # Read-only: the deploy pipeline resolves the newest running dora box and
        # waits for it to be SSM-online before sending procal-dora-migrate. These
        # Describe calls don't support resource scoping.
        Sid    = "ResolveDoraBoxForMigrate"
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ssm:DescribeInstanceInformation"
        ]
        Resource = "*"
      }
    ]
  })

  tags = local.common_tags
}

module "runner_ci_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.runner_role.role_name
  policy_arn = module.runner_ci_policy.policy_arn
}
