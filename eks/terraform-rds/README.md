# RDS PostgreSQL — Terraform

Creates a **private** PostgreSQL database inside the **EKS cluster's VPC**, so
the app's pods can reach it but the internet cannot.

It finds the VPC and private subnets by the tags that `eks/terraform` created,
so run this **after** the EKS cluster exists.

| File | Purpose |
|------|---------|
| `rds.tf` | Looks up the EKS VPC, creates SG (5432 from VPC only), subnet group, and the DB |
| `outputs.tf` | Endpoint, credentials, and a ready-made `kubectl create secret` command |

## Run it

```powershell
cd eks/terraform-rds
terraform init
terraform apply     # ~5-10 min to provision RDS
```

## Get the connection details

```powershell
terraform output db_endpoint
terraform output -raw db_password   # sensitive, printed only on request
```

## Wire it into the app

Create the Kubernetes Secret the backend reads (fill in the real password):

```powershell
$EP = terraform output -raw db_endpoint
$PW = terraform output -raw db_password
kubectl create secret generic db-credentials -n demo-app `
  --from-literal=PGHOST=$EP `
  --from-literal=PGPORT=5432 `
  --from-literal=PGUSER=appuser `
  --from-literal=PGPASSWORD=$PW `
  --from-literal=PGDATABASE=appdb `
  --from-literal=PGSSL=true
```

Then deploy the app (see `../../app/README.md`).

## Destroy it

```powershell
terraform destroy
```

Destroy the DB **before** destroying the EKS cluster/VPC, otherwise the VPC
can't be deleted while the DB's subnet group/SG still reference it.

## Notes
- `db.t3.micro` + 20 GB is Free-Tier-eligible for the first 12 months, but RDS
  still bills after that (~$13/mo). Destroy when done.
- `multi_az = false` and `skip_final_snapshot = true` keep the tutorial cheap
  and quick to tear down. Flip both on for anything real.
