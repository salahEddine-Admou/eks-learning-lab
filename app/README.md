# Demo App — backend + frontend + PostgreSQL

A small, realistic 3-tier app to deploy in the EKS tutorial:

```
Browser → Frontend (React + nginx) → Backend (Express API) → PostgreSQL
                                                              (local in dev,
                                                               RDS on EKS)
```

The app is a trivial "items" list (add / list / delete) — enough to prove that
traffic flows all the way from an AWS load balancer, through your pods, into a
managed database.

```
app/
├── backend/         Node/Express + pg. Reads DB config from env vars.
├── frontend/        React (Vite), built and served by nginx which proxies /api.
├── docker-compose.yml   Run the whole stack locally (with a local Postgres).
├── k8s/             Raw manifests to deploy on EKS (good for learning each object).
└── helm/demo-app/   Helm chart with test + prod environments (recommended).
```

The database for EKS is created by Terraform in `../eks/terraform-rds`.

---

## 1. Run locally first (no AWS needed)

Requires Docker Desktop.

```powershell
cd app
docker compose up --build
```

Open **http://localhost:8080**. Add a few items — they persist in the local
Postgres container. This confirms the app works before you touch EKS.

Stop and clean up:

```powershell
docker compose down -v      # -v also removes the postgres volume
```

---

## 2. Deploy on EKS

Assumes you already have an EKS cluster (from `../eks/README.md` or
`../eks/terraform`) and `kubectl` is pointed at it.

### 2a. Provision the database (RDS)

```powershell
cd ../eks/terraform-rds
terraform init
terraform apply
```

### 2b. Push the images to ECR

```powershell
$ACCOUNT = (aws sts get-caller-identity --query Account --output text)
$REGION  = "us-east-1"
$REGISTRY = "$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"

# Create the two repositories (ignore errors if they already exist)
aws ecr create-repository --repository-name eks-demo-backend  --region $REGION 2>$null
aws ecr create-repository --repository-name eks-demo-frontend --region $REGION 2>$null

# Log Docker in to ECR
aws ecr get-login-password --region $REGION | docker login --username AWS --password-stdin $REGISTRY

# Build, tag, push backend
docker build -t $REGISTRY/eks-demo-backend:latest ./app/backend
docker push $REGISTRY/eks-demo-backend:latest

# Build, tag, push frontend
docker build -t $REGISTRY/eks-demo-frontend:latest ./app/frontend
docker push $REGISTRY/eks-demo-frontend:latest
```

> Run the build commands from the repo root (`eks/`) so the `./app/...` paths
> resolve, or adjust the paths.

### 2c. Point the manifests at your images

The manifests use `<ACCOUNT>` as a placeholder. Replace it (your account is
`629108011299`), for example with PowerShell:

```powershell
cd app
(Get-Content k8s/backend.yaml)  -replace '<ACCOUNT>', $ACCOUNT | Set-Content k8s/backend.yaml
(Get-Content k8s/frontend.yaml) -replace '<ACCOUNT>', $ACCOUNT | Set-Content k8s/frontend.yaml
```

### 2d. Create the namespace + DB secret

```powershell
kubectl apply -f k8s/namespace.yaml

# Pull the DB details straight from the RDS Terraform outputs:
$EP = (terraform -chdir=../eks/terraform-rds output -raw db_endpoint)
$PW = (terraform -chdir=../eks/terraform-rds output -raw db_password)
kubectl create secret generic db-credentials -n demo-app `
  --from-literal=PGHOST=$EP `
  --from-literal=PGPORT=5432 `
  --from-literal=PGUSER=appuser `
  --from-literal=PGPASSWORD=$PW `
  --from-literal=PGDATABASE=appdb `
  --from-literal=PGSSL=true
```

### 2e. Deploy the app

```powershell
kubectl apply -f k8s/backend.yaml
kubectl apply -f k8s/frontend.yaml

kubectl get pods -n demo-app          # wait for all Running
kubectl logs -n demo-app deploy/backend   # should say "Database ready."
```

### 2f. Expose it via the ALB Ingress

Requires the AWS Load Balancer Controller (see `../eks/README.md` Step 5).

```powershell
kubectl apply -f k8s/ingress.yaml
kubectl get ingress -n demo-app demo-app   # wait for the ADDRESS (ALB DNS)
```

Open the ADDRESS in a browser. You now have:

```
Internet → ALB (Ingress) → frontend pods → backend pods → RDS PostgreSQL
```

Every layer of the tutorial working together. 🎉

> The raw manifests in `k8s/` are great for *learning* what each object is. For
> anything beyond one environment, use the Helm chart below instead — it removes
> the `<ACCOUNT>` hand-editing and gives you clean **test** and **prod** setups.

---

## 3. Deploy with Helm — test & prod environments

The Helm chart lives in `helm/demo-app/`. It packages the same objects
(backend, frontend, secret, ingress) but makes image tags, replica counts,
resources, and DB config **configurable per environment**.

```
helm/demo-app/
├── Chart.yaml
├── values.yaml          # defaults (registry, images, sizes)
├── values-test.yaml     # test overrides: 1 replica, chart creates the DB secret
├── values-prod.yaml     # prod overrides: 3 replicas, uses an existing DB secret
└── templates/           # backend, frontend, secret, ingress, NOTES
```

Each environment is a **separate Helm release in its own namespace**, so test
and prod are fully isolated (different pods, secrets, ALBs, and — via separate
RDS instances — different databases).

### Preview what will be applied (no cluster changes)

```powershell
cd app/helm
helm lint demo-app -f demo-app/values-test.yaml
helm template demo-app-test demo-app -f demo-app/values-test.yaml -n demo-app-test
```

### Deploy TEST

Edit `demo-app/values-test.yaml` with your test RDS endpoint, or pass secrets on
the command line so no password lands in git:

```powershell
cd app/helm
helm upgrade --install demo-app-test demo-app -f demo-app/values-test.yaml `
  -n demo-app-test --create-namespace `
  --set db.host=<test-rds-endpoint> `
  --set db.password=<test-password>

kubectl get pods -n demo-app-test
kubectl get ingress demo-app -n demo-app-test   # ALB URL
```

### Deploy PROD

Prod references an **existing** Secret (recommended — the password never touches
a values file). Create it first, then install:

```powershell
cd app/helm

# 1) Create the prod DB secret (e.g. from a prod RDS Terraform output)
kubectl create namespace demo-app-prod
kubectl create secret generic db-credentials -n demo-app-prod `
  --from-literal=PGHOST=<prod-rds-endpoint> `
  --from-literal=PGPORT=5432 `
  --from-literal=PGUSER=appuser `
  --from-literal=PGPASSWORD=<prod-password> `
  --from-literal=PGDATABASE=appdb `
  --from-literal=PGSSL=true

# 2) Install the release (uses tag "stable", 3 replicas)
helm upgrade --install demo-app-prod demo-app -f demo-app/values-prod.yaml `
  -n demo-app-prod
```

### Day-2 operations

```powershell
helm list -A                                  # see both releases
helm status demo-app-prod -n demo-app-prod
# Ship a new image build:
helm upgrade demo-app-prod demo-app -f demo-app/values-prod.yaml `
  -n demo-app-prod --set frontend.image.tag=stable-2 --set backend.image.tag=stable-2
helm rollback demo-app-prod -n demo-app-prod  # undo the last upgrade
```

> Tip: use distinct image tags per environment (`test`, `stable`) so promoting
> to prod is an explicit tag change, not "whatever `latest` happens to be."

---

## 4. Cleanup

Helm releases:

```powershell
helm uninstall demo-app-test -n demo-app-test; kubectl delete ns demo-app-test
helm uninstall demo-app-prod -n demo-app-prod; kubectl delete ns demo-app-prod
```

Raw-manifest version (if you used section 2):

```powershell
kubectl delete -f k8s/ingress.yaml --ignore-not-found   # removes the ALB
kubectl delete namespace demo-app                        # removes app + secret
```

Then the database and cluster:

```powershell
cd ../eks/terraform-rds; terraform destroy               # removes RDS
# then destroy the cluster (see eks/README.md)
```

Order matters: delete the Ingress (ALB) and RDS **before** tearing down the
cluster/VPC.

---

## How this maps to the tutorial concepts

| Tutorial concept | Where it appears here |
|------------------|-----------------------|
| Container image | `backend/Dockerfile`, `frontend/Dockerfile` |
| Registry | ECR repos `eks-demo-backend` / `eks-demo-frontend` |
| Pod / Deployment / Service | `k8s/backend.yaml`, `k8s/frontend.yaml` |
| Secret (config, not in image) | `db-credentials` secret → env vars in backend |
| Ingress → ALB → Target Group | `k8s/ingress.yaml` (Part B primitives!) |
| Node group = ASG | the nodes these pods run on |
| Managed database | RDS PostgreSQL in `eks/terraform-rds` |
| Packaging + environments | `helm/demo-app` chart with `values-test.yaml` / `values-prod.yaml` |
