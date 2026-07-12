#!/usr/bin/env bash
# Stop RDS + ASG (node group) to save cost WITHOUT deleting data.
#
# Usage:
#   ./stop.sh all              # stop apps + nodes + RDS
#   ./stop.sh test             # stop only test namespace
#   ./stop.sh infra            # only node group + RDS
#   ./stop.sh all --snapshot   # also take RDS snapshot first
#   ./stop.sh all --keep-alb   # keep ingress/ALB running
#
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ENV="${1:-all}"
SNAPSHOT=false
KEEP_ALB=false

for arg in "$@"; do
  case "$arg" in
    --snapshot) SNAPSHOT=true ;;
    --keep-alb) KEEP_ALB=true ;;
  esac
done

need_cmd aws
need_cmd kubectl

echo "=== STOP cost-saving | env=$ENV ==="

# --- Optional snapshot ---
if $SNAPSHOT || [[ "$ENV" == "all" || "$ENV" == "infra" ]]; then
  SNAP_NAME="${RDS_INSTANCE_ID}-stop-$(date +%Y%m%d-%H%M)"
  echo "Creating RDS snapshot: $SNAP_NAME ..."
  if aws rds create-db-snapshot \
      --db-instance-identifier "$RDS_INSTANCE_ID" \
      --db-snapshot-identifier "$SNAP_NAME" \
      --region "$REGION" >/dev/null; then
    echo "Snapshot started (runs in background)."
    state_set LAST_SNAPSHOT "$SNAP_NAME"
    state_set SNAPSHOT_AT "$(date -Iseconds)"
  fi
fi

# --- Stop app envs ---
stop_app() {
  local e="$1"
  local ns
  ns=$(namespace_for_env "$e")
  echo "Stopping app env: $e (namespace $ns) ..."
  kubectl scale deployment backend frontend -n "$ns" --replicas=0 2>/dev/null || true
  if ! $KEEP_ALB; then
    kubectl delete ingress demo-app -n "$ns" --ignore-not-found 2>/dev/null || true
    echo "  Ingress removed (ALB will be deleted)."
  fi
  state_set "STOPPED_${e}" "$(date -Iseconds)"
}

case "$ENV" in
  test|prod) stop_app "$ENV" ;;
  all) stop_app test; stop_app prod ;;
  infra) ;;
  *) die "Usage: $0 {test|prod|all|infra} [--snapshot] [--keep-alb]" ;;
esac

# --- Stop infra (node group + RDS) ---
if [[ "$ENV" == "all" || "$ENV" == "infra" ]]; then
  NG=$(get_nodegroup_name)
  echo "Scaling node group '$NG' to 0 ..."
  aws eks update-nodegroup-config \
    --cluster-name "$CLUSTER_NAME" \
    --nodegroup-name "$NG" \
    --region "$REGION" \
    --scaling-config "minSize=0,maxSize=${NODE_MAX},desiredSize=0" >/dev/null
  echo "Node group scaled to 0 (ASG has no workers)."

  RDS_STATUS=$(get_rds_status)
  case "$RDS_STATUS" in
    available)
      echo "Stopping RDS '$RDS_INSTANCE_ID' ..."
      aws rds stop-db-instance --db-instance-identifier "$RDS_INSTANCE_ID" --region "$REGION" >/dev/null
      state_set RDS_STOPPED_AT "$(date -Iseconds)"
      DUE=$(date -d "+${RDS_MAX_STOP_DAYS} days" -Iseconds 2>/dev/null || date -v+${RDS_MAX_STOP_DAYS}d -Iseconds 2>/dev/null || echo "in 7 days")
      state_set RDS_AUTO_START_DUE "$DUE"
      echo "RDS stop requested. Data on disk; AWS auto-starts after 7 days."
      ;;
    stopped)
      echo "RDS already stopped."
      ;;
    *)
      echo "RDS status is '$RDS_STATUS' — cannot stop now. Try when available."
      ;;
  esac
fi

echo ""
echo "=== STOP complete ==="
echo "Schedule ./rds-watch.sh daily (cron) to track the 7-day RDS limit."
echo "Start again: ./start.sh test   or   ./start.sh all"
