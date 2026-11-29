resource "aws_lb_target_group" "this" {
  name        = var.target_group_name
  port        = var.port
  protocol    = var.protocol
  vpc_id      = var.vpc_id
  target_type = var.target_type

  health_check {
    enabled             = true
    path                = var.health_check_path
    port                = var.health_check_port
    protocol            = var.health_check_protocol
    matcher             = var.health_check_matcher
    interval            = var.health_check_interval
    timeout             = var.health_check_timeout
    healthy_threshold   = var.healthy_threshold
    unhealthy_threshold = var.unhealthy_threshold
  }

  tags = var.tags

  # Replacements (e.g. a port change) deadlock delete-first: the old TG cannot
  # be deleted while a listener rule / ASG still references it. Create the new
  # TG first, repoint dependents, then delete. Requires a NAME change on
  # replacement (two TGs cannot share a name).
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_target_group_attachment" "this" {
  for_each = { for idx, id in var.target_ids : idx => id }

  target_group_arn = aws_lb_target_group.this.arn
  target_id        = each.value
  port             = var.port
}