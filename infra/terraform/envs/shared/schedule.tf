# Cost-saving stop/start schedule for the tooling boxes. EventBridge Scheduler
# calls the EC2 API directly (universal target) on a cron — no Lambda, no SSM.
# Stopped instances bill $0 compute; EBS data volumes persist, so Grafana/Sonar
# data survives. Off nights + weekends: start 08:00 Mon-Fri, stop 20:00 Mon-Fri
# (so Fri 20:00 -> Mon 08:00 stays off all weekend). Timezone Asia/Jakarta.

# The runner is EXEMPT by default (runner_scheduled = false): off-hours CI
# pipelines need it up 24/7, and a stopped runner made every night/weekend
# build fail. Set runner_scheduled = true to put it back on the schedule.
locals {
  tooling_instance_ids = concat(
    [
      module.monitoring.instance_id,
      module.sonarqube.instance_id,
    ],
    var.runner_scheduled ? [module.runner.instance_id] : [],
    var.ai_scheduled ? [module.ai.instance_id] : [],
  )
}

# Role EventBridge Scheduler assumes to call ec2:Start/StopInstances.
module "scheduler_role" {
  source = "../../modules/aws/security/iam_role"

  role_name        = "${local.name}-scheduler-role"
  role_description = "EventBridge Scheduler role to stop/start the tooling boxes"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "scheduler.amazonaws.com" }
    }]
  })
  permission_boundary_arn = var.permission_boundary_arn
  tags                    = local.common_tags
}

module "scheduler_policy" {
  source = "../../modules/aws/security/iam_policy"

  policy_name        = "${local.name}-scheduler-1"
  policy_description = "Stop/start the tooling instances"
  # Start/Stop scoped to our own instances only (Owner=Ch3-Group1) so the role
  # can never touch another team's EC2. DescribeInstances has no resource-level
  # permission, so it stays "*" (read-only, harmless).
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:StartInstances", "ec2:StopInstances"]
        Resource = "*"
        Condition = {
          StringEquals = { "aws:ResourceTag/Owner" = "Ch3-Group1" }
        }
      },
      {
        Effect   = "Allow"
        Action   = "ec2:DescribeInstances"
        Resource = "*"
      }
    ]
  })
  tags = local.common_tags
}

module "scheduler_attach" {
  source = "../../modules/aws/security/iam_attachment"

  role_name  = module.scheduler_role.role_name
  policy_arn = module.scheduler_policy.policy_arn
}

resource "aws_scheduler_schedule" "stop" {
  count = var.enable_scheduler ? 1 : 0

  name                         = "${local.name}-tooling-stop"
  schedule_expression          = var.stop_schedule
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:stopInstances"
    role_arn = module.scheduler_role.role_arn
    input    = jsonencode({ InstanceIds = local.tooling_instance_ids })
  }
}

resource "aws_scheduler_schedule" "start" {
  count = var.enable_scheduler ? 1 : 0

  name                         = "${local.name}-tooling-start"
  schedule_expression          = var.start_schedule
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:startInstances"
    role_arn = module.scheduler_role.role_arn
    input    = jsonencode({ InstanceIds = local.tooling_instance_ids })
  }
}
