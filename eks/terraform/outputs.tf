output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "node_group_asg_hint" {
  description = "How to find the ASG that backs your node group."
  value       = "Run: aws autoscaling describe-auto-scaling-groups --query \"AutoScalingGroups[?contains(AutoScalingGroupName,'${var.cluster_name}')].AutoScalingGroupName\" --output text --region ${var.region}"
}

output "configure_kubectl" {
  description = "Run this to point kubectl at the new cluster."
  value       = "aws eks update-kubeconfig --name ${var.cluster_name} --region ${var.region}"
}
