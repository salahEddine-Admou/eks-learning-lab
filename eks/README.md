# Part B — EKS: the same primitives, automated by Kubernetes

Now you'll see that everything from Part A reappears inside EKS — but Kubernetes wires it up for you.

**Mapping from Part A → EKS:**

| Part A (plain EC2) | Part B (EKS) |
|--------------------|--------------|
| You created an **ASG** | EKS **managed node group** = an ASG (you'll literally find it in the ASG console) |
| You created a **Launch Template** | The node group creates one for you |
| You created a **Target Group** + **ALB** by hand | A Kubernetes **Ingress** creates the ALB + Target Group automatically |
| You attached TG to ASG | The **AWS Load Balancer Controller** registers pod/node targets automatically |

**Two ways to expose an app in EKS (you'll try both):**
- **Service `type: LoadBalancer`** → creates a **Network Load Balancer (NLB)** (Layer 4).
- **Ingress** → creates an **Application Load Balancer (ALB)** (Layer 7) via the AWS Load Balancer Controller.

---

## Prerequisites

- Everything from the root README, plus **helm**. Install on Windows:

```powershell
winget install Helm.Helm
# or: choco install kubernetes-helm
helm version
```

- Confirm tools:

```powershell
aws sts get-caller-identity
eksctl version
kubectl version --client
```

> COST: the EKS control plane is **$0.10/hr (~$73/mo)** and runs even with zero nodes. Plus nodes, a NAT gateway, and any load balancers. **Destroy the cluster the moment you finish a session** (see Cleanup).

---

## Option 1 — Manual build (fastest path: `eksctl` + `kubectl`)

`eksctl` is the official CLI. One command builds the VPC, cluster, and node group (which is an ASG). This is "manual" in the sense that you run each command and watch what happens, versus declaring it all in Terraform.

### Step 1 — Create the cluster + node group (~15-20 min)

```powershell
eksctl create cluster `
  --name eks-demo `
  --region us-east-1 `
  --version 1.30 `
  --nodegroup-name demo-ng `
  --node-type t3.small `
  --nodes 2 --nodes-min 1 --nodes-max 3 `
  --managed
```

While it runs, `eksctl` is creating: a VPC (public+private subnets, NAT gateway), the EKS control plane, IAM roles, and a **managed node group**.

### Step 2 — See that the node group IS an ASG

```powershell
# kubectl was auto-configured by eksctl. Check your nodes:
kubectl get nodes

# Now find the SAME machines as an Auto Scaling Group — this is the key insight:
aws autoscaling describe-auto-scaling-groups `
  --query "AutoScalingGroups[?contains(AutoScalingGroupName,'demo-ng')].{Name:AutoScalingGroupName,Min:MinSize,Max:MaxSize,Desired:DesiredCapacity}" `
  --output table --region us-east-1
```

You'll see an ASG whose desired capacity = your node count. **The EKS node group is an ASG** — exactly what you built by hand in Part A. Open the EC2 → Auto Scaling Groups console to see it visually.

### Step 3 — Deploy a sample app

```powershell
kubectl apply -f k8s/deployment.yaml
kubectl get pods -o wide     # watch until Running
```

### Step 4 — Expose it via a Service → creates an NLB

```powershell
kubectl apply -f k8s/service-nlb.yaml
kubectl get svc nginx-nlb    # wait for EXTERNAL-IP (an NLB DNS name) to appear
```

Behind the scenes AWS created an **NLB + Target Group** pointing at your nodes. Find it:

```powershell
aws elbv2 describe-load-balancers --query "LoadBalancers[?Type=='network'].DNSName" --output text --region us-east-1
```

Open `http://<EXTERNAL-IP>` in a browser. That's a Service-managed load balancer.

### Step 5 — Expose it via an Ingress → creates an ALB

For Ingress → ALB you need the **AWS Load Balancer Controller**. This add-on watches Ingress objects and creates ALBs + Target Groups (just like you did manually in Part A, but automatic).

```powershell
# 1) Associate an IAM OIDC provider with the cluster (lets pods assume IAM roles)
eksctl utils associate-iam-oidc-provider --cluster eks-demo --region us-east-1 --approve

# 2) Download and create the IAM policy the controller needs
curl -o iam-policy.json https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v2.7.2/docs/install/iam_policy.json
$PolicyArn = (aws iam create-policy --policy-name AWSLoadBalancerControllerIAMPolicy --policy-document file://iam-policy.json --query "Policy.Arn" --output text)

# 3) Create a Kubernetes service account bound to that IAM policy (IRSA)
eksctl create iamserviceaccount `
  --cluster eks-demo --region us-east-1 `
  --namespace kube-system --name aws-load-balancer-controller `
  --attach-policy-arn $PolicyArn --approve

# 4) Install the controller with Helm
helm repo add eks https://aws.github.io/eks-charts
helm repo update
helm install aws-load-balancer-controller eks/aws-load-balancer-controller `
  -n kube-system `
  --set clusterName=eks-demo `
  --set serviceAccount.create=false `
  --set serviceAccount.name=aws-load-balancer-controller

kubectl get deployment -n kube-system aws-load-balancer-controller
```

Now create the Ingress:

```powershell
kubectl apply -f k8s/ingress-alb.yaml
kubectl get ingress nginx-ingress    # wait for the ADDRESS (an ALB DNS name)
```

Open the ADDRESS in a browser. You now have an **ALB + Target Group** created *by Kubernetes*. Confirm in the console (EC2 → Load Balancers / Target Groups) — same objects you built manually in Part A.

---

## Option 2 — See `eks/terraform/`

The Terraform version builds the VPC + cluster + node group (and optionally the Load Balancer Controller) declaratively. Read `terraform/README.md`.

---

## Cleanup (IMPORTANT — the control plane bills hourly)

If you used `eksctl`:

```powershell
# delete k8s objects that created load balancers first, so their ALB/NLB go away
kubectl delete -f k8s/ingress-alb.yaml --ignore-not-found
kubectl delete -f k8s/service-nlb.yaml --ignore-not-found
Start-Sleep 30

# then delete the whole cluster (removes node group ASG, VPC, NAT gateway, etc.)
eksctl delete cluster --name eks-demo --region us-east-1

# optional: remove the IAM policy you created
aws iam delete-policy --policy-arn $PolicyArn
```

If you used Terraform: `cd terraform; terraform destroy`.

**Verify nothing is left:** check EKS, EC2 (instances + ASGs), Load Balancers, and NAT Gateways consoles.
