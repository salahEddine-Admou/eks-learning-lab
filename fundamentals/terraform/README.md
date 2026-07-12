# Fundamentals — Terraform

The same stack as the manual guide (`../README.md`), as code. Each file maps to steps you did by hand:

| File | Manual step it replaces |
|------|-------------------------|
| `network.tf` | Step 0 — find VPC + subnets, resolve AMI |
| `security.tf` | Step 1 — the two security groups |
| `asg.tf` | Steps 2 & 5 — launch template + Auto Scaling Group |
| `alb.tf` | Steps 3 & 4 — target group + ALB + listener |
| `outputs.tf` | prints the ALB URL for you |

## Run it

```powershell
cd fundamentals/terraform
terraform init
terraform plan      # read this! see exactly what will be created
terraform apply     # type yes to confirm
```

After ~3 minutes for instances to boot, open the `alb_url` from the output. Refresh a few times → different instance IDs = load balancing working.

Test self-healing: terminate an instance in the EC2 console and watch the ASG replace it while the site stays up.

## Inspect what got created

```powershell
terraform output
terraform state list          # every resource Terraform manages
terraform show                # full details
```

## Destroy it (stops billing)

```powershell
terraform destroy   # type yes
```

One command tears down everything — this is why infra-as-code beats clicking. Compare to the multi-step manual cleanup in `../README.md`.

## Notes

- Uses your **default VPC** and its public subnets to stay cheap (no NAT gateway). The EKS part builds a proper VPC.
- If you have no default VPC (some accounts don't), tell me and I'll add a small VPC module here.
- State is stored locally in `terraform.tfstate`. For real projects you'd use a remote backend (S3 + DynamoDB); that's covered conceptually in the EKS part.
