# A real VPC built from scratch (unlike the fundamentals part which reused the
# default VPC). EKS needs subnets across multiple AZs, both public (for
# internet-facing load balancers) and private (for worker nodes).

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.8"

  name = "${var.cluster_name}-vpc"
  cidr = var.vpc_cidr

  azs             = local.azs
  private_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
  public_subnets  = ["10.0.101.0/24", "10.0.102.0/24"]

  # NAT gateway lets private worker nodes reach the internet (pull images, etc).
  # single_nat_gateway keeps cost down (one NAT instead of one per AZ).
  enable_nat_gateway = true
  single_nat_gateway = true

  # These tags tell the AWS Load Balancer Controller which subnets to use.
  public_subnet_tags = {
    "kubernetes.io/role/elb" = "1"
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = "1"
  }
}
