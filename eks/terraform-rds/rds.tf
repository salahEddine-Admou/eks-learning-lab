# This config attaches an RDS PostgreSQL instance to the SAME VPC that the EKS
# cluster (eks/terraform) created. It looks the VPC up by name rather than
# hard-coding IDs, so it stays decoupled from the other state file.

# --- Find the EKS VPC + its private subnets by the tags the VPC module set ---
data "aws_vpc" "eks" {
  filter {
    name   = "tag:Name"
    values = ["${var.cluster_name}-vpc"]
  }
}

data "aws_subnets" "private" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.eks.id]
  }
  # Private subnets were tagged with this in eks/terraform/vpc.tf.
  tags = {
    "kubernetes.io/role/internal-elb" = "1"
  }
}

# --- Password: use provided value, or generate a strong random one ---
resource "random_password" "db" {
  count            = var.db_password == "" ? 1 : 0
  length           = 20
  special          = true
  override_special = "!#$%^&*()-_=+"
}

locals {
  db_password = var.db_password != "" ? var.db_password : random_password.db[0].result
}

# --- Security group: allow Postgres (5432) only from inside the VPC ---
# The EKS worker nodes live in this VPC, so their pods can reach the DB while
# the DB stays private (never exposed to the internet).
resource "aws_security_group" "rds" {
  name        = "${var.cluster_name}-rds-sg"
  description = "Allow PostgreSQL from within the EKS VPC"
  vpc_id      = data.aws_vpc.eks.id

  ingress {
    description = "PostgreSQL from VPC"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.eks.cidr_block]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.cluster_name}-rds-sg" }
}

# --- Subnet group: place the DB across the private subnets (multi-AZ ready) ---
resource "aws_db_subnet_group" "rds" {
  name       = "${var.cluster_name}-rds-subnets"
  subnet_ids = data.aws_subnets.private.ids

  tags = { Name = "${var.cluster_name}-rds-subnets" }
}

# --- The RDS PostgreSQL instance ---
resource "aws_db_instance" "postgres" {
  identifier     = "${var.cluster_name}-postgres"
  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  allocated_storage = var.allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = local.db_password

  db_subnet_group_name   = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds.id]

  # Private only — no public IP. Reachable only from inside the VPC (the pods).
  publicly_accessible = false
  multi_az            = false

  # Tutorial-friendly settings: no final snapshot, quick to destroy.
  skip_final_snapshot = true
  deletion_protection = false

  tags = { Name = "${var.cluster_name}-postgres" }
}
