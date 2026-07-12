# The EKS cluster + a managed node group.
# The official module handles the control plane, IAM roles, OIDC provider,
# security groups, and the node group (which is backed by an Auto Scaling Group).

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 20.8"

  cluster_name    = var.cluster_name
  cluster_version = var.cluster_version

  # Give your CLI user admin access to the cluster automatically.
  enable_cluster_creator_admin_permissions = true
  cluster_endpoint_public_access           = true

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Core add-ons every cluster needs.
  cluster_addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni    = {}
  }

  # THIS is the ASG. A managed node group is implemented as an Auto Scaling
  # Group of EC2 instances — the same primitive you built in Part A.
  eks_managed_node_groups = {
    demo-ng = {
      instance_types = [var.instance_type]

      min_size     = var.min_size
      max_size     = var.max_size
      desired_size = var.desired_size
    }
  }
}
