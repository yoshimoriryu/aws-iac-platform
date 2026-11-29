resource "aws_lb_listener" "this" {
  load_balancer_arn = var.alb_arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = var.default_action_type
    target_group_arn = var.default_action_type == "forward" ? var.target_group_arn : null

    dynamic "redirect" {
      for_each = var.default_action_type == "redirect" ? [1] : []
      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }

  tags = var.tags
}