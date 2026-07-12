# EKS from scratch: ASG, Load Balancers & Target Groups

A hands-on learning path. You build every piece **twice**:

1. **Manually** (AWS Console + AWS CLI) so you understand what each button does.
2. **With Terraform** so you can reproduce it in seconds and read infra as code.

> Your environment (already detected): account `629108011299`, region `us-east-1`, AWS CLI v2, Terraform 1.6.6, `kubectl`, `eksctl`. Only `helm` is missing (needed for the EKS part; install instructions are in `eks/README.md`).

---

## The one idea that makes this click

**EKS is built on the same primitives you want to learn.** You do not learn them separately from EKS — they *are* EKS's building blocks:

| Primitive | What it is | Where it shows up in EKS |
|-----------|-----------|--------------------------|
| **Auto Scaling Group (ASG)** | A group of identical EC2 instances that AWS keeps at a desired count and can scale up/down | An EKS **managed node group is literally an ASG**. Your worker nodes live in it. |
| **Target Group (TG)** | A list of "backends" (EC2 instances or IPs) + health checks that a load balancer sends traffic to | A Kubernetes **Service / Ingress creates Target Groups** pointing at your nodes or pods |
| **Load Balancer (ALB/NLB)** | The public entry point that distributes traffic across a Target Group | A Kubernetes **Service `type: LoadBalancer` → NLB**, an **Ingress → ALB** |

So the plan is: **learn the bricks, then see how EKS assembles them for you.**

```
                    Internet
                       │
                 ┌─────▼─────┐
                 │    ALB    │   (Load Balancer)
                 └─────┬─────┘
                       │  forwards to
                 ┌─────▼─────┐
                 │  Target   │   (Target Group + health checks)
                 │  Group    │
                 └─────┬─────┘
                       │  registers targets from
                 ┌─────▼─────┐
                 │    ASG    │   (Auto Scaling Group)
                 │ ┌──┐┌──┐  │
                 │ │EC2││EC2│ │  ← identical instances, auto-replaced/scaled
                 │ └──┘└──┘  │
                 └───────────┘
```

In EKS the EC2 instances are your **worker nodes**, and Kubernetes wires the ALB/TG to your **pods** automatically.

---

## Learning path (do these in order)

### Part A — Fundamentals: `fundamentals/`
Build ASG + ALB + Target Group with **plain EC2** (no Kubernetes yet). This is the fastest way to *feel* how the three pieces connect.

- `fundamentals/README.md` — manual build (Console + CLI), step by step
- `fundamentals/terraform/` — the same thing as Terraform

**You will end with:** a public ALB URL that load-balances across 2 auto-scaling web servers. Kill an instance → the ASG replaces it. Traffic keeps flowing.

### Part B — EKS: `eks/`
Now the real thing. Create an EKS cluster, see that its node group is an ASG, deploy an app, and expose it through both an NLB (Service) and an ALB (Ingress).

- `eks/README.md` — manual build (`eksctl` / CLI + Console)
- `eks/terraform/` — the same cluster as Terraform
- `eks/k8s/` — sample app + Service (NLB) + Ingress (ALB) manifests

**You will end with:** a running EKS cluster where you can point at the node group and say "that's an ASG", and open an app URL served through an AWS load balancer.

### Part C — Real app + database: `app/`
A small 3-tier app to deploy on the cluster so the tutorial isn't just "hello world":

```
Browser → ALB → Frontend (React+nginx) → Backend (Express) → PostgreSQL (RDS)
```

- `app/backend/` + `app/frontend/` — containerized services
- `app/docker-compose.yml` — run the whole thing locally first (with a local Postgres)
- `app/k8s/` — deploy on EKS (Deployments, Services, Secret, ALB Ingress)
- `eks/terraform-rds/` — Terraform that adds an RDS PostgreSQL DB into the EKS VPC

**You will end with:** items you add in the browser being stored in a managed AWS database, with traffic flowing through every layer you built.

---

## Prerequisites checklist

- [x] AWS account + credentials (`aws sts get-caller-identity` works)
- [x] AWS CLI v2, Terraform ≥ 1.5, `kubectl`, `eksctl`
- [ ] `helm` (only for Part B — see `eks/README.md`)
- [ ] Understand you will be billed (see below)

---

## COST WARNING (read this)

These are **real, billable resources**. Rough on-demand costs in `us-east-1`:

| Resource | Approx cost |
|----------|-------------|
| ALB / NLB | ~$0.02/hr (~$16/mo) each + data |
| EC2 `t3.small` | ~$0.02/hr each |
| **EKS control plane** | **$0.10/hr (~$73/mo)** — charged even with zero nodes |
| NAT Gateway (if used) | ~$0.045/hr (~$32/mo) + data |

**Always destroy what you create when you finish a session.** Each part's README has a "Cleanup" section. For Terraform it is simply `terraform destroy`. Leaving an EKS cluster + NAT gateway running overnight can cost several dollars.

---

## How to use this repo

1. Read this file (done!).
2. `cd fundamentals` and follow `README.md` — do it manually first, then Terraform.
3. `cd eks` and follow `README.md`.
4. **Destroy everything** at the end of each session.

Everything defaults to region `us-east-1` and small/cheap instance types. Every command is copy-pasteable for PowerShell on Windows.
