variable "region" {
  type    = string
  default = "us-east-1"
}

variable "cluster_name" {
  description = "Name of the EKS cluster whose VPC the DB will join. Used to find the VPC/subnets."
  type        = string
  default     = "eks-demo"
}

variable "db_name" {
  type    = string
  default = "appdb"
}

variable "db_username" {
  type    = string
  default = "appuser"
}

variable "db_password" {
  description = "Master password. Leave empty to auto-generate a random one (shown in outputs)."
  type        = string
  default     = ""
  sensitive   = true
}

variable "instance_class" {
  description = "RDS instance size. db.t3.micro is Free-Tier eligible."
  type        = string
  default     = "db.t3.micro"
}

variable "allocated_storage" {
  type    = number
  default = 20
}

variable "engine_version" {
  type    = string
  default = "16.3"
}
