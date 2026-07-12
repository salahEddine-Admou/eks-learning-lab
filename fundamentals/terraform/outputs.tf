output "alb_url" {
  description = "Open this in a browser. Refresh to see different instance IDs."
  value       = "http://${aws_lb.web.dns_name}"
}

output "target_group_arn" {
  value = aws_lb_target_group.web.arn
}

output "asg_name" {
  value = aws_autoscaling_group.web.name
}
