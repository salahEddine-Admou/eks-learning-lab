# Launch Template: the blueprint for each EC2 instance the ASG creates.
resource "aws_launch_template" "web" {
  name_prefix   = "${var.name}-web-"
  image_id      = data.aws_ssm_parameter.al2023.value
  instance_type = var.instance_type

  vpc_security_group_ids = [aws_security_group.web.id]

  # Startup script: install Apache and serve a page showing the instance ID,
  # so refreshing the ALB URL visibly demonstrates load balancing.
  user_data = base64encode(<<-EOF
    #!/bin/bash
    dnf install -y httpd
    TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
    IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
    echo "<h1>Hello from $IID</h1>" > /var/www/html/index.html
    systemctl enable --now httpd
  EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-web" }
  }
}

# Auto Scaling Group: keeps `desired_capacity` instances running across AZs.
# The `target_group_arns` line is the MAGIC LINK: instances launched here are
# auto-registered as targets, and terminated ones are auto-deregistered.
resource "aws_autoscaling_group" "web" {
  name                = "${var.name}-asg"
  min_size            = var.min_size
  max_size            = var.max_size
  desired_capacity    = var.desired_capacity
  vpc_zone_identifier = data.aws_subnets.default.ids

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest"
  }

  target_group_arns = [aws_lb_target_group.web.arn]

  # Use the load balancer's health check to decide if an instance is healthy.
  # If the ALB marks an instance unhealthy, the ASG replaces it.
  health_check_type         = "ELB"
  health_check_grace_period = 90

  tag {
    key                 = "Name"
    value               = "${var.name}-web"
    propagate_at_launch = true
  }
}
