# -----------------------------------------------------------------------------
# Application Load Balancer in the public subnets
#   HTTPS 443 with the platform's certificate -> target group (servers on HTTP 80)
#   HTTP 80 -> 301 redirect to HTTPS
# -----------------------------------------------------------------------------

# Internet-facing on purpose: it serves the public site.
# trivy:ignore:AWS-0053
resource "aws_lb" "this" {
  name               = "${local.name_prefix}-alb"
  load_balancer_type = "application"
  internal           = false
  subnets            = local.public_subnet_ids
  security_groups    = [aws_security_group.alb.id]

  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "web" {
  name     = "${local.name_prefix}-web"
  port     = 80
  protocol = "HTTP"
  vpc_id   = local.vpc_id

  # Servers leave quickly during scale-in and instance refresh.
  deregistration_delay = 30

  health_check {
    path                = "/healthz.html"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = local.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}
