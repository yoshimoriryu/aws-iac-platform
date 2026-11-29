mock_provider "aws" {}

variables {
  asg_name           = "test-asg"
  subnet_ids         = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef0"]
  launch_template_id = "lt-12345678"
}

run "name_and_subnets_passed_through" {
  command = plan

  assert {
    condition     = aws_autoscaling_group.this.name == "test-asg"
    error_message = "ASG name must equal var.asg_name"
  }

  assert {
    condition     = length(aws_autoscaling_group.this.vpc_zone_identifier) == 2
    error_message = "ASG must span all provided subnets"
  }
}

run "default_sizes_safe" {
  command = plan

  assert {
    condition     = aws_autoscaling_group.this.min_size == 1
    error_message = "Default min_size must be 1"
  }

  assert {
    condition     = aws_autoscaling_group.this.max_size == 3
    error_message = "Default max_size must be 3"
  }

  assert {
    condition     = aws_autoscaling_group.this.desired_capacity == 1
    error_message = "Default desired_capacity must be 1"
  }
}

run "health_check_defaults_to_elb" {
  command = plan

  assert {
    condition     = aws_autoscaling_group.this.health_check_type == "ELB"
    error_message = "health_check_type must default to ELB (catches app-level failures)"
  }

  assert {
    condition     = aws_autoscaling_group.this.health_check_grace_period == 300
    error_message = "health_check_grace_period must default to 300s"
  }
}

run "rolling_refresh_configured" {
  command = plan

  assert {
    condition     = aws_autoscaling_group.this.instance_refresh[0].strategy == "Rolling"
    error_message = "Instance refresh must use Rolling strategy"
  }
}

run "launch_template_wired" {
  command = plan

  assert {
    condition     = aws_autoscaling_group.this.launch_template[0].id == "lt-12345678"
    error_message = "ASG must reference provided launch_template_id"
  }

  assert {
    condition     = aws_autoscaling_group.this.launch_template[0].version == "$Latest"
    error_message = "Default launch_template_version must be \\$Latest"
  }
}

run "tags_propagate_at_launch" {
  command = plan

  variables {
    tags = { Environment = "test", Application = "demo" }
  }

  assert {
    condition = alltrue([
      for t in aws_autoscaling_group.this.tag : t.propagate_at_launch == true
    ])
    error_message = "All ASG tags must propagate to launched instances"
  }
}

run "invalid_health_check_type_rejected" {
  command = plan

  variables {
    health_check_type = "INVALID"
  }

  expect_failures = [var.health_check_type]
}

run "scheduling_off_by_default" {
  command = plan

  assert {
    condition     = length(aws_autoscaling_schedule.scale_down) == 0 && length(aws_autoscaling_schedule.scale_up) == 0
    error_message = "Scheduled scaling must be absent unless enable_scheduled_scaling is true"
  }
}

run "scheduling_parks_at_zero_and_restores" {
  command = plan

  variables {
    enable_scheduled_scaling = true
    min_size                 = 2
    desired_capacity         = 2
    max_size                 = 4
  }

  assert {
    condition = (aws_autoscaling_schedule.scale_down[0].min_size == 0
      && aws_autoscaling_schedule.scale_down[0].desired_capacity == 0
    && aws_autoscaling_schedule.scale_down[0].max_size == 0)
    error_message = "scale_down must park the ASG at 0/0/0"
  }

  assert {
    condition = (aws_autoscaling_schedule.scale_up[0].min_size == 2
      && aws_autoscaling_schedule.scale_up[0].desired_capacity == 2
    && aws_autoscaling_schedule.scale_up[0].max_size == 4)
    error_message = "scale_up must restore configured min/desired/max capacities"
  }

  assert {
    condition     = aws_autoscaling_schedule.scale_down[0].time_zone == "Asia/Jakarta"
    error_message = "schedule must use the configured time zone"
  }
}
