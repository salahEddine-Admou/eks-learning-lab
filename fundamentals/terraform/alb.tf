# Target Group: the list of backends + health check. Starts empty; the ASG
# registers/deregisters instances into it automatically.
resource "aws_lb_target_group" "web" {
  name        = "${var.name}-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = data.aws_vpc.default.id
  target_type = "instance"

  health_check {
    path                = "/"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 15
    timeout             = 5
    matcher             = "200"
  }

  tags = { Name = "${var.name}-tg" }
}

# Application Load Balancer: internet-facing, spread across all default subnets
# (multiple AZs) for high availability.
resource "aws_lb" "web" {
  name               = "${var.name}-alb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb.id]
  subnets            = data.aws_subnets.default.ids

  tags = { Name = "${var.name}-alb" }
}

# Listener: receives HTTP on port 80 and forwards to the target group.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}
