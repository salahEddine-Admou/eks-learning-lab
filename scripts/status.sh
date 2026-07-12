#!/usr/bin/env bash
# Quick status of cost-saving resources.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

echo "=== Cost-saving status ==="

RDS_STATUS=$(get_rds_status)
RDS_EP=$(get_rds_endpoint)
echo "RDS ($RDS_INSTANCE_ID): $RDS_STATUS  $RDS_EP"

NG=$(get_nodegroup_name)
SCALING=$(aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" \
  --nodegroup-name "$NG" --region "$REGION" \
  --query "nodegroup.scalingConfig" --output json)
echo "Node group ($NG): $SCALING"

kubectl get nodes --no-headers 2>/dev/null | while read -r line; do
  echo "  node: $line"
done

for e in test prod; do
  ns=$(namespace_for_env "$e")
  echo ""
  echo "Env $e ($ns):"
  kubectl get pods -n "$ns" --no-headers 2>/dev/null | while read -r line; do
    echo "  $line"
  done || echo "  (no pods)"
  url=$(kubectl get ingress demo-app -n "$ns" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)
  [[ -n "$url" ]] && echo "  URL: http://$url"
done

STOPPED_AT=$(state_get RDS_STOPPED_AT)
if [[ -n "$STOPPED_AT" ]]; then
  echo ""
  echo "State: RDS stopped at $STOPPED_AT (AWS auto-starts at 7 days)"
fi
