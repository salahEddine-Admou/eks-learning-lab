# RUNBOOK — every step & command, end to end

The single copy-paste guide for the whole tutorial. Windows / PowerShell.
Region `us-east-1`, account `629108011299`.

**Order of the whole thing:**
1. [Prerequisites](#0-prerequisites)
2. [Part A — Fundamentals (ASG + ALB + TG)](#part-a--fundamentals)
3. [Build & push the app images](#part-b1--build--push-images)
4. [Create the EKS cluster](#part-b2--create-the-eks-cluster)
5. [Install the AWS Load Balancer Controller](#part-b3--aws-load-balancer-controller)
6. [Provision RDS PostgreSQL](#part-b4--rds-postgresql)
7. [Deploy the app (Helm: test + prod)](#part-b5--deploy-the-app-with-helm)
8. [Verify everything](#part-b6--verify)
9. [CLEANUP (do this!)](#cleanup)

> COST: the EKS control plane is **$0.10/hr (~$73/mo)** and the NAT gateway
> ~$0.045/hr — both bill even while idle. RDS + ALBs add more. **Run the
> cleanup section the moment you stop for the day.**

Legend: 💲 = creates billable resources. 🔍 = read-only / safe.

---

## 0. Prerequisites

```powershell
# 🔍 Confirm tools + identity
aws sts get-caller-identity
aws configure get region        # should print us-east-1
terraform version
kubectl version --client
eksctl version
helm version
docker version

# Handy variables for this session
$REGION   = "us-east-1"
$ACCOUNT  = (aws sts get-caller-identity --query Account --output text)
$REGISTRY = "$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"
$CLUSTER  = "eks-demo"
"$REGISTRY | cluster=$CLUSTER"
```

---

## Part A — Fundamentals

Plain EC2: ASG + ALB + Target Group. Learn the primitives before EKS.
Full manual (Console + CLI) walkthrough is in `fundamentals/README.md`.
Fastest path = Terraform:

```powershell
# 🔍 Preview
cd C:\Users\salah\Downloads\eks\fundamentals\terraform
terraform init
terraform plan

# 💲 Create (ALB + 2x t3.micro in an ASG). ~3 min to serve.
terraform apply        # type: yes

# Open the URL it prints; refresh to see load balancing across instances
terraform output alb_url
```

Try self-healing: terminate an instance in the EC2 console → the ASG replaces it.

```powershell
# 🧹 Tear down Part A before moving on (or leave it, it's cheap)
terraform destroy      # type: yes
```

---

## Part B.1 — Build & push images

```powershell
cd C:\Users\salah\Downloads\eks

# 💲 (tiny) Create the two ECR repositories (ignore "already exists")
aws ecr create-repository --repository-name eks-demo-backend  --region $REGION 2>$null
aws ecr create-repository --repository-name eks-demo-frontend --region $REGION 2>$null

# Log Docker in to ECR
aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin $REGISTRY

# Build + push backend
docker build -t "$REGISTRY/eks-demo-backend:latest" ./app/backend
docker push "$REGISTRY/eks-demo-backend:latest"

# Build + push frontend
docker build -t "$REGISTRY/eks-demo-frontend:latest" ./app/frontend
docker push "$REGISTRY/eks-demo-frontend:latest"

# 🔍 Confirm the images are in ECR
aws ecr list-images --repository-name eks-demo-backend  --region $REGION
aws ecr list-images --repository-name eks-demo-frontend --region $REGION
```

> Tip: also tag `:test` and `:stable` so the Helm environments can pull distinct
> tags (see Part B.5):
> ```powershell
> foreach ($t in "test","stable") {
>   docker tag "$REGISTRY/eks-demo-backend:latest"  "$REGISTRY/eks-demo-backend:$t";  docker push "$REGISTRY/eks-demo-backend:$t"
>   docker tag "$REGISTRY/eks-demo-frontend:latest" "$REGISTRY/eks-demo-frontend:$t"; docker push "$REGISTRY/eks-demo-frontend:$t"
> }
> ```

### Test the app locally first (optional, free)

```powershell
cd C:\Users\salah\Downloads\eks\app
docker compose up --build       # open http://localhost:8080
docker compose down -v          # stop + wipe local DB
```

---

## Part B.2 — Create the EKS cluster

Two options — pick ONE.

### Option A: Terraform (declarative, matches the repo)

```powershell
# 🔍 Preview (no cost yet)
cd C:\Users\salah\Downloads\eks\eks\terraform
terraform init
terraform plan

# 💲💲 Create VPC + EKS control plane + node group (an ASG). ~15-20 min.
terraform apply        # type: yes

# Point kubectl at the new cluster (copy the exact command from output)
aws eks update-kubeconfig --name $CLUSTER --region $REGION
```

### Option B: eksctl (one command)

```powershell
# 💲💲 ~15-20 min
eksctl create cluster --name $CLUSTER --region $REGION --version 1.30 `
  --nodegroup-name demo-ng --node-type t3.small `
  --nodes 2 --nodes-min 1 --nodes-max 3 --managed
```

### Verify + see that the node group IS an ASG

```powershell
kubectl get nodes
aws autoscaling describe-auto-scaling-groups `
  --query "AutoScalingGroups[?contains(AutoScalingGroupName,'$CLUSTER')].{Name:AutoScalingGroupName,Desired:DesiredCapacity}" `
  --output table --region $REGION
```

---

## Part B.3 — AWS Load Balancer Controller

Needed so a Kubernetes Ingress creates an ALB. (If you used Terraform Option A,
the OIDC provider already exists; the associate step below is a no-op then.)

```powershell
# 1) OIDC provider (lets pods assume IAM roles)
eksctl utils associate-iam-oidc-provider --cluster $CLUSTER --region $REGION --approve

# 2) IAM policy the controller needs
curl -o iam-policy.json https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v2.7.2/docs/install/iam_policy.json
$POLICY_ARN = (aws iam create-policy --policy-name AWSLoadBalancerControllerIAMPolicy --policy-document file://iam-policy.json --query "Policy.Arn" --output text)
# If it already exists:
if (-not $POLICY_ARN) { $POLICY_ARN = "arn:aws:iam::$ACCOUNT`:policy/AWSLoadBalancerControllerIAMPolicy" }

# 3) Service account bound to that policy (IRSA)
eksctl create iamserviceaccount --cluster $CLUSTER --region $REGION `
  --namespace kube-system --name aws-load-balancer-controller `
  --attach-policy-arn $POLICY_ARN --approve

# 4) Install via Helm
helm repo add eks https://aws.github.io/eks-charts
helm repo update
helm install aws-load-balancer-controller eks/aws-load-balancer-controller `
  -n kube-system `
  --set clusterName=$CLUSTER `
  --set serviceAccount.create=false `
  --set serviceAccount.name=aws-load-balancer-controller

# 5) Confirm it's running
kubectl get deployment -n kube-system aws-load-balancer-controller
```

---

## Part B.4 — RDS PostgreSQL

Adds a private database into the EKS VPC.

```powershell
# 🔍 Preview
cd C:\Users\salah\Downloads\eks\eks\terraform-rds
terraform init
terraform plan

# 💲 Create RDS (db.t3.micro). ~5-10 min.
terraform apply        # type: yes

# 🔍 Grab connection details
$DB_HOST = (terraform output -raw db_endpoint)
$DB_PW   = (terraform output -raw db_password)
"DB_HOST=$DB_HOST"
```

---

## Part B.5 — Deploy the app with Helm

Two isolated environments, each in its own namespace.

### TEST

```powershell
cd C:\Users\salah\Downloads\eks\app\helm

# 💲 (ALB) Install test release; pass DB creds on the CLI (not in git)
helm upgrade --install demo-app-test demo-app -f demo-app/values-test.yaml `
  -n demo-app-test --create-namespace `
  --set image.registry=$REGISTRY `
  --set db.host=$DB_HOST `
  --set db.password=$DB_PW

kubectl get pods -n demo-app-test
```

### PROD

```powershell
# 1) Create the prod DB secret out-of-band (password never in a values file)
kubectl create namespace demo-app-prod
kubectl create secret generic db-credentials -n demo-app-prod `
  --from-literal=PGHOST=$DB_HOST `
  --from-literal=PGPORT=5432 `
  --from-literal=PGUSER=appuser `
  --from-literal=PGPASSWORD=$DB_PW `
  --from-literal=PGDATABASE=appdb `
  --from-literal=PGSSL=true

# 2) 💲 (ALB) Install prod release (3 replicas, tag "stable")
helm upgrade --install demo-app-prod demo-app -f demo-app/values-prod.yaml `
  -n demo-app-prod `
  --set image.registry=$REGISTRY

kubectl get pods -n demo-app-prod
```

> If you did NOT create the `:test` / `:stable` tags in Part B.1, add
> `--set backend.image.tag=latest --set frontend.image.tag=latest` to the
> commands above.

### Day-2

```powershell
helm list -A                                   # see both releases
helm upgrade demo-app-prod demo-app -f demo-app/values-prod.yaml -n demo-app-prod `
  --set image.registry=$REGISTRY --set backend.image.tag=stable-2 --set frontend.image.tag=stable-2
helm rollback demo-app-prod -n demo-app-prod   # undo last upgrade
```

---

## Part B.6 — Verify

```powershell
# Pods healthy
kubectl get pods -n demo-app-test
kubectl logs -n demo-app-test deploy/backend      # expect "Database ready."

# Public URL (wait ~2-3 min for the ALB to come up)
kubectl get ingress demo-app -n demo-app-test `
  -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"
```

Open that hostname in a browser → add an item → it persists in RDS. Full path:

```
Internet → ALB (Ingress) → frontend pods → backend pods → RDS PostgreSQL
```

Confirm the ALB + Target Group exist (the Part A primitives, auto-created):

```powershell
aws elbv2 describe-load-balancers --query "LoadBalancers[].DNSName" --output text --region $REGION
aws elbv2 describe-target-groups  --query "TargetGroups[].TargetGroupName" --output text --region $REGION
```

---

## CLEANUP

Do this in order (delete things that created AWS load balancers BEFORE the VPC).

```powershell
# 1) Helm releases (removes app + their ALBs)
helm uninstall demo-app-test -n demo-app-test 2>$null; kubectl delete ns demo-app-test 2>$null
helm uninstall demo-app-prod -n demo-app-prod 2>$null; kubectl delete ns demo-app-prod 2>$null
Start-Sleep 30

# 2) RDS
cd C:\Users\salah\Downloads\eks\eks\terraform-rds
terraform destroy      # type: yes

# 3) Load Balancer Controller (optional) + its IAM
helm uninstall aws-load-balancer-controller -n kube-system 2>$null

# 4) The cluster
#    If created with Terraform:
cd C:\Users\salah\Downloads\eks\eks\terraform
terraform destroy      # type: yes
#    If created with eksctl instead:
# eksctl delete cluster --name $CLUSTER --region $REGION

# 5) Fundamentals (if still running)
cd C:\Users\salah\Downloads\eks\fundamentals\terraform
terraform destroy      # type: yes

# 6) (Optional) delete ECR images/repos + IAM policy
aws ecr delete-repository --repository-name eks-demo-backend  --force --region $REGION
aws ecr delete-repository --repository-name eks-demo-frontend --force --region $REGION
aws iam delete-policy --policy-arn "arn:aws:iam::$ACCOUNT`:policy/AWSLoadBalancerControllerIAMPolicy" 2>$null
```

### Verify nothing bills anymore

```powershell
aws eks list-clusters --region $REGION
aws elbv2 describe-load-balancers --query "LoadBalancers[].LoadBalancerName" --output text --region $REGION
aws rds describe-db-instances --query "DBInstances[].DBInstanceIdentifier" --output text --region $REGION
aws ec2 describe-nat-gateways --filter "Name=state,Values=available" --query "NatGateways[].NatGatewayId" --output text --region $REGION
```

All four should be empty. If anything remains, delete it in the console.

---

## Pause & save money (without losing data)

Use the bash scripts in `scripts/` to **stop** RDS + ASG + apps, then **start** only the env you need.

```bash
cd scripts
chmod +x *.sh

# Stop everything (snapshot + scale ASG to 0 + stop RDS + remove ALBs)
./stop.sh all --snapshot

# Start only test when you need it
./start.sh test

# Start prod
./start.sh prod

# Daily: watch RDS 7-day auto-start limit + optional auto-restore
./rds-watch.sh --auto-start
```

**RDS 7-day rule:** AWS auto-starts a stopped RDS after 7 days (data preserved). Add a cron job — see `scripts/README.md`.

**Still bills while paused:** EKS control plane (~$73/mo), NAT gateway (~$32/mo), RDS storage (~$2/mo).

---

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Ingress has no ADDRESS | Load Balancer Controller not installed/healthy — see Part B.3; `kubectl logs -n kube-system deploy/aws-load-balancer-controller` |
| Backend `CrashLoopBackOff` | DB secret wrong/missing. `kubectl get secret db-credentials -n <ns>`; check `kubectl logs deploy/backend -n <ns>` |
| `no basic auth credentials` on push | Re-run the `aws ecr get-login-password ... | docker login` step |
| Pods `ImagePullBackOff` | `image.registry` wrong or tag not pushed; verify with `aws ecr list-images` |
| DB connection timeout | RDS SG must allow 5432 from the VPC (Terraform handles this); confirm cluster + RDS share the VPC |
| `terraform destroy` on VPC fails | An ALB/RDS still references it — delete Helm releases + RDS first |
