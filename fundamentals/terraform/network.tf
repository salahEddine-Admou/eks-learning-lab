# Instead of creating a VPC from scratch, we reuse the account's DEFAULT VPC
# and its public subnets. This keeps the fundamentals example cheap and simple
# (no NAT gateway). The EKS part (Part B) builds a real VPC from scratch.

data "aws_vpc" "default" {
  default = true
}

# All subnets in the default VPC (one per AZ, already public).
data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# The latest Amazon Linux 2023 AMI, resolved automatically for the region.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
