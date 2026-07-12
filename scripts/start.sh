#!/usr/bin/env bash
# Start a stopped environment (test, prod, or all). No data loss.
#
# Usage:
#   ./start.sh test
#   ./start.sh prod
#   ./start.sh all
#   ./start.sh test --nodes 2
#
set -euo pipefail
source "$(dirname "$0")/lib.sh"

ENV="${1:-test}"
NODES=0
shift 2>/dev/null || true

while [[ $# -gt 0 ]]; do
  case "$1" in
    --nodes) NODES="${2:-0}"; shift 2 ;;
    --nodes=*) NODES="${1#*=}"; shift ;;
    *) shift ;;
  esac
done

DESIRED=$NODES
[[ "$DESIRED" -eq 0 ]] && DESIRED=$NODE_DESIRED

need_cmd aws
need_cmd kubectl
need_cmd helm

echo "=== START environment | env=$ENV ==="

# --- 1) Start RDS ---
RDS_STATUS=$(get_rds_status)
echo "RDS status: $RDS_STATUS"

if [[ "$RDS_STATUS" == "stopped" ]]; then
  echo "Starting RDS '$RDS_INSTANCE_ID' ..."
  aws rds start-db-instance --db-instance-identifier "$RDS_INSTANCE_ID" --region "$REGION" >/dev/null
fi

echo "Waiting for RDS to become available (upgrades may run first) ..."
for i in $(seq 1 120); do
  RDS_STATUS=$(get_rds_status)
  echo "  RDS: $RDS_STATUS"
  [[ "$RDS_STATUS" == "available" ]] && break
  [[ "$RDS_STATUS" == "failed" || "$RDS_STATUS" == "incompatible-restore" ]] && \
    die "RDS entered bad state: $RDS_STATUS"
  sleep 15
done

[[ "$(get_rds_status)" == "available" ]] || die "RDS not available after 30 minutes"

DB_HOST=$(get_rds_endpoint)
echo "RDS available at $DB_HOST"
state_set RDS_LAST_STARTED "$(date -Iseconds)"
state_set RDS_ENDPOINT "$DB_HOST"

# --- 2) Scale node group ---
NG=$(get_nodegroup_name)
echo "Scaling node group '$NG' to $DESIRED ..."
aws eks update-nodegroup-config \
  --cluster-name "$CLUSTER_NAME" \
  --nodegroup-name "$NG" \
  --region "$REGION" \
  --scaling-config "minSize=${NODE_MIN},maxSize=${NODE_MAX},desiredSize=${DESIRED}" >/dev/null

echo "Waiting for worker nodes ..."
for i in $(seq 1 60); do
  READY=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready " || true)
  echo "  Nodes Ready: $READY / $DESIRED"
  [[ "$READY" -ge "$DESIRED" ]] && break
  sleep 10
done

# --- 3) Helm deploy ---
start_helm_env() {
  local e="$1"
  local name ns values
  name=$(release_for_env "$e")
  ns=$(namespace_for_env "$e")
  values=$(values_for_env "$e")

  echo "Starting Helm release: $name ..."
  if [[ "$e" == "test" ]]; then
    [[ -f "${TF_RDS_DIR}/terraform.tfstate" ]] || die "Missing ${TF_RDS_DIR}/terraform.tfstate for DB password"
    DB_PW=$(cd "$TF_RDS_DIR" && terraform output -raw db_password)
    helm upgrade --install "$name" "$CHART_DIR" \
      -f "${CHART_DIR}/${values}" \
      -n "$ns" --create-namespace \
      --set "image.registry=${REGISTRY}" \
      --set "db.host=${DB_HOST}" \
      --set "db.password=${DB_PW}"
  else
    helm upgrade --install "$name" "$CHART_DIR" \
      -f "${CHART_DIR}/${values}" \
      -n "$ns" --create-namespace \
      --set "image.registry=${REGISTRY}"
  fi

  kubectl rollout status deployment/backend -n "$ns" --timeout=180s
  kubectl rollout status deployment/frontend -n "$ns" --timeout=180s
}

case "$ENV" in
  test|prod) start_helm_env "$ENV" ;;
  all) start_helm_env test; start_helm_env prod ;;
  *) die "Usage: $0 {test|prod|all} [--nodes N]" ;;
esac

echo ""
echo "=== START complete ==="
for e in $( [[ "$ENV" == "all" ]] && echo "test prod" || echo "$ENV" ); do
  ns=$(namespace_for_env "$e")
  url=$(kubectl get ingress demo-app -n "$ns" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
  if [[ -n "$url" ]]; then
    echo "$e URL: http://$url"
  else
    echo "$e ALB still provisioning — run: kubectl get ingress -n $ns"
  fi
done
