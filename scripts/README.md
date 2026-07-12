# Cost-saving scripts (bash)

Stop RDS + ASG (node group) **without deleting data**, then start only the env you need.

Requires: `bash`, `aws`, `kubectl`, `helm`, `terraform` (for test env DB password).

## What gets stopped (data preserved)

| Resource | Stop method | Data lost? | Still bills? |
|----------|-------------|------------|--------------|
| **RDS** | `stop-db-instance` | No | ~$2/mo storage |
| **ASG / node group** | Scale to `desired=0` | No | Nothing for EC2 |
| **App pods** | `kubectl scale --replicas=0` | No | Nothing |
| **ALB** | Delete Ingress | No | ALB stops (~$16/mo saved) |
| **EKS control plane** | Cannot stop | — | ~$73/mo always |
| **NAT gateway** | Not stopped | — | ~$32/mo always |

## RDS 7-day rule

AWS **auto-starts** stopped RDS after **7 days** (data preserved; upgrades may run on start).

## Setup (once)

```bash
cd scripts
chmod +x *.sh
```

On Windows use **Git Bash** or **WSL**.

## Commands

```bash
cd scripts

# --- STOP ---
./stop.sh all --snapshot      # full stop: apps + nodes + RDS (+ safety snapshot)
./stop.sh test                # stop only test (prod keeps running)
./stop.sh infra               # only node group + RDS

# --- START ---
./start.sh test               # start test only
./start.sh prod               # start prod only
./start.sh all                # start everything
./start.sh test --nodes 2     # custom node count

# --- STATUS ---
./status.sh

# --- DAILY WATCHER (7-day RDS + auto-restore) ---
./rds-watch.sh
./rds-watch.sh --auto-start
./rds-watch.sh --auto-start --env test
```

## Cron (Linux / WSL / Mac)

```cron
0 8 * * * /path/to/eks/scripts/rds-watch.sh --auto-start >> /path/to/eks/scripts/rds-watch.log 2>&1
```

## Typical workflow

**Stop for the weekend:**
```bash
./stop.sh all --snapshot
```

**Monday — only test:**
```bash
./start.sh test
```

**After AWS auto-started RDS on day 7:**
```bash
./rds-watch.sh --auto-start    # or manually: ./start.sh all
```

## Edit settings

Change cluster name, RDS id, account id in `lib.sh`.

## Files

| File | Purpose |
|------|---------|
| `lib.sh` | Config + shared helpers |
| `stop.sh` | Stop env(s) |
| `start.sh` | Start env(s) |
| `rds-watch.sh` | 7-day RDS watcher |
| `status.sh` | Quick status |
| `.cost-saving-state.env` | Runtime state (gitignored) |
