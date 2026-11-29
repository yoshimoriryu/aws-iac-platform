resource "aws_autoscaling_group" "this" {
  name                      = var.asg_name
  min_size                  = var.min_size
  max_size                  = var.max_size
  desired_capacity          = var.desired_capacity
  vpc_zone_identifier       = var.subnet_ids
  target_group_arns         = var.target_group_arns
  health_check_type         = var.health_check_type
  health_check_grace_period = var.health_check_grace_period

  launch_template {
    id      = var.launch_template_id
    version = var.launch_template_version
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = var.min_healthy_percentage
    }
  }

  dynamic "tag" {
    for_each = var.tags
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
}

# Cost-saving scheduled scaling. Unlike pet EC2 (ec2:StopInstances), ASG members
# cannot be stopped — the ASG respawns them. Instead scale capacity to 0 off-hours
# and back up in the morning. min/max/desired all go to 0 on the way down (an ASG
# requires min <= desired <= max, so dropping desired alone while min stays >0 is
# rejected). Recurrence cron is evaluated in var.schedule_time_zone. Gated off by
# default so existing envs are untouched until they opt in.
resource "aws_autoscaling_schedule" "scale_down" {
  count = var.enable_scheduled_scaling ? 1 : 0

  scheduled_action_name  = "${var.asg_name}-scale-down"
  autoscaling_group_name = aws_autoscaling_group.this.name
  recurrence             = var.scale_down_recurrence
  time_zone              = var.schedule_time_zone
  min_size               = 0
  desired_capacity       = 0
  max_size               = 0
}

resource "aws_autoscaling_schedule" "scale_up" {
  count = var.enable_scheduled_scaling ? 1 : 0

  scheduled_action_name  = "${var.asg_name}-scale-up"
  autoscaling_group_name = aws_autoscaling_group.this.name
  recurrence             = var.scale_up_recurrence
  time_zone              = var.schedule_time_zone
  min_size               = var.min_size
  desired_capacity       = var.desired_capacity
  max_size               = var.max_size
}