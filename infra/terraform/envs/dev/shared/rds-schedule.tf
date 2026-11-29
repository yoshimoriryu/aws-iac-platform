# Cost-saving stop/start schedule for the RDS instance. EventBridge Scheduler
# calls the RDS API directly (universal target) on a cron — no Lambda. A stopped
# RDS bills $0 instance-hours; storage persists, so data survives. Single-AZ only
# (Multi-AZ instances cannot be stopped) — all g1 RDS are single-AZ.
#
# Ordering: the DB must be AVAILABLE before the app ASGs scale up at 08:00, or
# app health checks fail with no database. RDS cold-start takes ~3-5 min, so it
# starts at 07:45 to lead the apps; stop at 20:00 (apps are already at 0 by then).
# AWS force-starts a stopped RDS after 7 days — the nightly/weekend gap stays well
# under that. Timezone Asia/Jakarta, matching the tooling scheduler.

# Role EventBridge Scheduler assumes to call rds:Start/StopDBInstance.
module "rds_scheduler_role" {
  source = "../../../modules/aws/security/iam_role"

  role_name        = "${var.application}-${var.group_name}-${var.environment}-rds-scheduler-role"
  role_description = "EventBridge Scheduler role to stop/start the RDS instance"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "scheduler.amazonaws.com" }
    }]
  })
  permission_boundary_arn = var.permission_boundary_arn
  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "rds_scheduler_policy" {
  source = "../../../modules/aws/security/iam_policy"

  policy_name        = "${var.application}-${var.group_name}-${var.environment}-rds-scheduler-1"
  policy_description = "Stop/start this env's RDS instance"
  # Start/Stop scoped to this env's RDS ARN only. DescribeDBInstances has no
  # resource-level permission, so it stays "*" (read-only, harmless).
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["rds:StartDBInstance", "rds:StopDBInstance"]
        Resource = module.rds.db_instance_arn
      },
      {
        Effect   = "Allow"
        Action   = "rds:DescribeDBInstances"
        Resource = "*"
      }
    ]
  })
  tags = {
    Environment = var.environment
    Application = var.application
  }
}

module "rds_scheduler_attach" {
  source = "../../../modules/aws/security/iam_attachment"

  role_name  = module.rds_scheduler_role.role_name
  policy_arn = module.rds_scheduler_policy.policy_arn
}

resource "aws_scheduler_schedule" "rds_stop" {
  count = var.enable_rds_scheduler ? 1 : 0

  name                         = "${var.application}-${var.group_name}-${var.environment}-rds-stop"
  schedule_expression          = var.rds_stop_schedule
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:rds:stopDBInstance"
    role_arn = module.rds_scheduler_role.role_arn
    input    = jsonencode({ DbInstanceIdentifier = module.rds.db_instance_id })
  }
}

resource "aws_scheduler_schedule" "rds_start" {
  count = var.enable_rds_scheduler ? 1 : 0

  name                         = "${var.application}-${var.group_name}-${var.environment}-rds-start"
  schedule_expression          = var.rds_start_schedule
  schedule_expression_timezone = var.schedule_timezone

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:rds:startDBInstance"
    role_arn = module.rds_scheduler_role.role_arn
    input    = jsonencode({ DbInstanceIdentifier = module.rds.db_instance_id })
  }
}
