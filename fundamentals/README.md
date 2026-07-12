# Part A — Fundamentals: ASG + ALB + Target Group (plain EC2)

Goal: build a public web endpoint that load-balances across **2 auto-scaling web servers**, with **no Kubernetes**. Once this feels natural, EKS is easy because EKS just automates these same pieces.

**What you will create:**

```
Internet → ALB → Target Group → ASG (2× t3.micro running a tiny web server)
```

Do it **manually first** (below), then in `terraform/`.

> Region: `us-east-1`. Everything here stays in the AWS Free Tier or close to it, EXCEPT the ALB (~$0.02/hr). Destroy it when done (see Cleanup).

---

## Concepts in one paragraph each

- **VPC / Subnets**: Your private network in AWS. A **subnet** lives in one Availability Zone (AZ). For a load balancer to be highly available it needs subnets in **at least 2 AZs**.
- **Security Group (SG)**: A stateful firewall attached to instances/load balancers. Rules say what traffic is allowed in/out.
- **Launch Template**: A blueprint for an EC2 instance (AMI, instance type, SG, startup script). The ASG uses it to stamp out identical instances.
- **Auto Scaling Group (ASG)**: Keeps `desired` instances running across your subnets. If one dies, it launches a replacement. Can scale on metrics.
- **Target Group (TG)**: A set of targets (here: EC2 instances) + a health check. The load balancer only sends traffic to *healthy* targets.
- **Application Load Balancer (ALB)**: Layer-7 (HTTP) load balancer. A **listener** (e.g. port 80) has rules that **forward** to a Target Group.
- **The magic link**: You attach the **Target Group to the ASG**. Now every instance the ASG launches is auto-registered as a target, and every instance it terminates is auto-deregistered. This is exactly what EKS does with node groups.

---

## Option 1 — Build it in the AWS Console (recommended first time)

This builds visual intuition. ~20 minutes.

### Step 0 — Pick 2 subnets in the default VPC
1. Console → **VPC** → **Subnets**. You already have a default VPC with a subnet per AZ.
2. Note **two** subnet IDs in different AZs (e.g. `us-east-1a` and `us-east-1b`). Write them down.

### Step 1 — Security groups (two of them)
Console → **EC2** → **Security Groups** → **Create security group**.

**SG #1 — `fund-alb-sg`** (for the load balancer):
- Inbound: `HTTP` (port 80) from `0.0.0.0/0` (anywhere).
- Outbound: leave default (all).

**SG #2 — `fund-web-sg`** (for the EC2 instances):
- Inbound: `HTTP` (port 80) — but for **Source** choose the security group `fund-alb-sg`. This means "only the ALB can reach my web servers." That's the secure pattern.
- Outbound: leave default (all).

### Step 2 — Launch Template
Console → **EC2** → **Launch Templates** → **Create launch template**.
- Name: `fund-web-lt`
- AMI: **Amazon Linux 2023** (search in the AMI box; pick the free-tier-eligible one).
- Instance type: `t3.micro`
- Key pair: *(optional — skip; we won't SSH)*
- Network settings → Security groups: select **`fund-web-sg`**.
- Expand **Advanced details** → scroll to **User data**, paste this (installs a tiny web server that prints the instance ID):

```bash
#!/bin/bash
dnf install -y httpd
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
IID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
echo "<h1>Hello from $IID</h1>" > /var/www/html/index.html
systemctl enable --now httpd
```

- Create the template.

### Step 3 — Target Group
Console → **EC2** → **Target Groups** → **Create target group**.
- Target type: **Instances**
- Name: `fund-tg`
- Protocol/Port: `HTTP` / `80`
- VPC: your default VPC
- Health check path: `/`
- Create. (Leave targets empty — the ASG will register them for you.)

### Step 4 — Application Load Balancer
Console → **EC2** → **Load Balancers** → **Create load balancer** → **Application Load Balancer**.
- Name: `fund-alb`
- Scheme: **Internet-facing**
- Network mapping: select your **two subnets** (2 AZs).
- Security groups: select **`fund-alb-sg`** (remove default if present).
- Listeners: `HTTP:80` → **Forward to** `fund-tg`.
- Create. Note the ALB's **DNS name** (looks like `fund-alb-....us-east-1.elb.amazonaws.com`).

### Step 5 — Auto Scaling Group (the piece that ties it together)
Console → **EC2** → **Auto Scaling Groups** → **Create Auto Scaling group**.
- Name: `fund-asg`
- Launch template: **`fund-web-lt`**
- Network: select the **same two subnets**.
- **Load balancing** → **Attach to an existing load balancer** → **Choose from your load balancer target groups** → select **`fund-tg`**. *(This is the magic link.)*
- Health checks: turn on **ELB** health checks (so the ASG replaces instances the ALB marks unhealthy).
- Group size: Desired `2`, Min `1`, Max `3`.
- Create.

### Step 6 — Watch it work
1. **Target Groups** → `fund-tg` → **Targets** tab: after ~2-3 min the 2 instances turn **healthy**.
2. Open `http://<ALB-DNS-name>` in a browser. Refresh a few times → you'll see **different instance IDs**. That's load balancing.
3. **Kill an instance**: EC2 → Instances → select one → **Terminate**. Watch the ASG launch a replacement automatically, and the ALB keep serving from the survivor. This is *self-healing infrastructure* — the core value of an ASG.

**You just built the exact pattern EKS uses for worker nodes.** ✅

---

## Option 2 — Build it with the AWS CLI (PowerShell)

Same thing, scriptable. Run these in order in PowerShell. Variables persist across commands in one session.

```powershell
$Region = "us-east-1"

# --- Discover default VPC and two subnets in different AZs ---
$VpcId = (aws ec2 describe-vpcs --filters "Name=isDefault,Values=true" --query "Vpcs[0].VpcId" --output text --region $Region)
$Subnets = (aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VpcId" --query "Subnets[?MapPublicIpOnLaunch==``true``].SubnetId" --output text --region $Region).Split()
$Subnet1 = $Subnets[0]; $Subnet2 = $Subnets[1]
"VPC=$VpcId  Subnet1=$Subnet1  Subnet2=$Subnet2"

# --- Security groups ---
$AlbSg = (aws ec2 create-security-group --group-name fund-alb-sg --description "ALB SG" --vpc-id $VpcId --query GroupId --output text --region $Region)
aws ec2 authorize-security-group-ingress --group-id $AlbSg --protocol tcp --port 80 --cidr 0.0.0.0/0 --region $Region | Out-Null

$WebSg = (aws ec2 create-security-group --group-name fund-web-sg --description "Web SG" --vpc-id $VpcId --query GroupId --output text --region $Region)
# Allow HTTP only FROM the ALB security group:
aws ec2 authorize-security-group-ingress --group-id $WebSg --protocol tcp --port 80 --source-group $AlbSg --region $Region | Out-Null
"AlbSg=$AlbSg  WebSg=$WebSg"

# --- Latest Amazon Linux 2023 AMI (via SSM public parameter) ---
$Ami = (aws ssm get-parameters --names "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64" --query "Parameters[0].Value" --output text --region $Region)
"AMI=$Ami"

# --- User data (base64) ---
$UserData = @"
#!/bin/bash
dnf install -y httpd
TOKEN=`$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
IID=`$(curl -s -H "X-aws-ec2-metadata-token: `$TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
echo "<h1>Hello from `$IID</h1>" > /var/www/html/index.html
systemctl enable --now httpd
"@
$UserDataB64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($UserData))

# --- Launch template ---
$LtData = "{""ImageId"":""$Ami"",""InstanceType"":""t3.micro"",""SecurityGroupIds"":[""$WebSg""],""UserData"":""$UserDataB64""}"
$LtId = (aws ec2 create-launch-template --launch-template-name fund-web-lt --launch-template-data $LtData --query "LaunchTemplate.LaunchTemplateId" --output text --region $Region)
"LaunchTemplate=$LtId"

# --- Target group ---
$TgArn = (aws elbv2 create-target-group --name fund-tg --protocol HTTP --port 80 --vpc-id $VpcId --target-type instance --health-check-path / --query "TargetGroups[0].TargetGroupArn" --output text --region $Region)
"TargetGroup=$TgArn"

# --- Load balancer + listener ---
$AlbArn = (aws elbv2 create-load-balancer --name fund-alb --type application --scheme internet-facing --subnets $Subnet1 $Subnet2 --security-groups $AlbSg --query "LoadBalancers[0].LoadBalancerArn" --output text --region $Region)
aws elbv2 create-listener --load-balancer-arn $AlbArn --protocol HTTP --port 80 --default-actions "Type=forward,TargetGroupArn=$TgArn" --region $Region | Out-Null
$AlbDns = (aws elbv2 describe-load-balancers --load-balancer-arns $AlbArn --query "LoadBalancers[0].DNSName" --output text --region $Region)
"ALB URL: http://$AlbDns"

# --- Auto Scaling Group attached to the target group (the magic link) ---
aws autoscaling create-auto-scaling-group `
  --auto-scaling-group-name fund-asg `
  --launch-template "LaunchTemplateId=$LtId,Version=`$Latest" `
  --min-size 1 --max-size 3 --desired-capacity 2 `
  --vpc-zone-identifier "$Subnet1,$Subnet2" `
  --target-group-arns $TgArn `
  --health-check-type ELB --health-check-grace-period 90 `
  --region $Region

Write-Host "Wait ~3 minutes, then open: http://$AlbDns"
```

Check health / see it balance:

```powershell
aws elbv2 describe-target-health --target-group-arn $TgArn --query "TargetHealthDescriptions[].TargetHealth.State" --output text --region $Region
# Then in a browser, refresh http://$AlbDns a few times to see different instance IDs
```

---

## Cleanup (do this when done — stops billing)

**Console:** delete in this order: Auto Scaling Group → Load Balancer → Target Group → Launch Template → the two Security Groups.

**CLI (same session, uses the variables above):**

```powershell
aws autoscaling delete-auto-scaling-group --auto-scaling-group-name fund-asg --force-delete --region $Region
Start-Sleep 60
aws elbv2 delete-load-balancer --load-balancer-arn $AlbArn --region $Region
Start-Sleep 30
aws elbv2 delete-target-group --target-group-arn $TgArn --region $Region
aws ec2 delete-launch-template --launch-template-id $LtId --region $Region
# SGs can only be deleted after the resources using them are gone:
aws ec2 delete-security-group --group-id $WebSg --region $Region
aws ec2 delete-security-group --group-id $AlbSg --region $Region
```

---

## Now do it as code

Once the manual build makes sense, go to [`terraform/`](./terraform) and create the *same stack* with `terraform apply`. Compare the Terraform resources to the steps above — they map 1:1.

Then head to Part B: [`../eks`](../eks).
