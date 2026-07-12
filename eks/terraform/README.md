# EKS — Terraform

Builds a real VPC, an EKS cluster, and a managed node group (= an ASG) using the
official community modules. Files:

| File | Purpose |
|------|---------|
| `vpc.tf` | A from-scratch VPC: 2 public + 2 private subnets across 2 AZs, 1 NAT gateway |
| `eks.tf` | EKS control plane + managed node group (backed by an Auto Scaling Group) |
| `outputs.tf` | kubectl config command + how to find the node group's ASG |

We use the `terraform-aws-modules/vpc` and `terraform-aws-modules/eks` modules
because writing every IAM role, OIDC provider, and security group by hand is
hundreds of lines. The modules are the industry standard; read their generated
plan to see exactly what they create.

## Run it (~15-20 minutes for apply)

```powershell
cd eks/terraform
terraform init
terraform plan
terraform apply     # type yes
```

## Use the cluster

```powershell
# Copy the `configure_kubectl` output value and run it, e.g.:
aws eks update-kubeconfig --name eks-demo --region us-east-1

kubectl get nodes

# Prove the node group is an ASG:
aws autoscaling describe-auto-scaling-groups `
  --query "AutoScalingGroups[?contains(AutoScalingGroupName,'eks-demo')].{Name:AutoScalingGroupName,Desired:DesiredCapacity}" `
  --output table --region us-east-1

# Deploy the sample app + expose it (see ../k8s and ../README.md):
kubectl apply -f ../k8s/deployment.yaml
kubectl apply -f ../k8s/service-nlb.yaml
kubectl get svc nginx-nlb   # wait for the NLB EXTERNAL-IP
```

## Ingress → ALB

The ALB path needs the AWS Load Balancer Controller add-on. The simplest route
is the Helm install documented in `../README.md` (Step 5). It works the same
whether the cluster was created by `eksctl` or Terraform.

> Wiring the controller *inside* this Terraform is possible (helm + kubernetes
> providers + an IRSA role from the eks module), but it introduces provider
> chicken-and-egg ordering that trips up beginners. Keeping it a separate Helm
> step is clearer for learning. Ask me if you want the fully-Terraformed version.

## Destroy it (IMPORTANT)

```powershell
# If you created load balancers via k8s, delete them first so AWS releases them:
kubectl delete -f ../k8s/ingress-alb.yaml --ignore-not-found
kubectl delete -f ../k8s/service-nlb.yaml --ignore-not-found
Start-Sleep 30

terraform destroy   # type yes
```

The EKS control plane bills at ~$0.10/hr and the NAT gateway ~$0.045/hr even
while idle, so always destroy when you stop for the day.

## Remote state (concept)

This example keeps state locally in `terraform.tfstate`. For team/real use you'd
configure an S3 backend + DynamoDB lock table so state is shared and safe:

```hcl
# backend.tf (example — create the bucket/table first)
terraform {
  backend "s3" {
    bucket         = "my-tf-state-bucket"
    key            = "eks-demo/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "my-tf-locks"
    encrypt        = true
  }
}
```
