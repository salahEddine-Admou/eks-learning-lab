#!/usr/bin/env bash
# Shared config + helpers for cost-saving scripts.
# Source this file:  source "$(dirname "$0")/lib.sh"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Config (edit if your resources differ) ---
REGION="us-east-1"
CLUSTER_NAME="eks-demo"
RDS_INSTANCE_ID="eks-demo-postgres"
ACCOUNT_ID="629108011299"

NODE_MIN=1
NODE_MAX=3
NODE_DESIRED=2
RDS_MAX_STOP_DAYS=7

CHART_DIR="${SCRIPT_DIR}/../app/helm/demo-app"
TF_RDS_DIR="${SCRIPT_DIR}/../eks/terraform-rds"
REGISTRY="${ACCOUNT_ID}.dkr.ecr.${REGION}.amazonaws.com"

STATE_FILE="${SCRIPT_DIR}/.cost-saving-state.env"
LOG_FILE="${SCRIPT_DIR}/rds-watch.log"

# Helm releases
RELEASE_TEST_NAME="demo-app-test"
RELEASE_TEST_NS="demo-app-test"
RELEASE_TEST_VALUES="values-test.yaml"

RELEASE_PROD_NAME="demo-app-prod"
RELEASE_PROD_NS="demo-app-prod"
RELEASE_PROD_VALUES="values-prod.yaml"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

die() { echo "ERROR: $*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' not found in PATH"
}

get_nodegroup_name() {
  local ng
  ng=$(aws eks list-nodegroups --cluster-name "$CLUSTER_NAME" --region "$REGION" \
    --query "nodegroups[0]" --output text 2>/dev/null) || die "Could not find node group for $CLUSTER_NAME"
  echo "$ng"
}

get_rds_status() {
  aws rds describe-db-instances --db-instance-identifier "$RDS_INSTANCE_ID" --region "$REGION" \
    --query "DBInstances[0].DBInstanceStatus" --output text 2>/dev/null
}

get_rds_endpoint() {
  aws rds describe-db-instances --db-instance-identifier "$RDS_INSTANCE_ID" --region "$REGION" \
    --query "DBInstances[0].Endpoint.Address" --output text 2>/dev/null
}

# Simple key=value state file (no jq needed)
state_get() {
  local key="$1"
  [[ -f "$STATE_FILE" ]] && grep -E "^${key}=" "$STATE_FILE" 2>/dev/null | head -1 | cut -d= -f2-
}

state_set() {
  local key="$1" val="$2"
  touch "$STATE_FILE"
  if grep -qE "^${key}=" "$STATE_FILE" 2>/dev/null; then
    # portable in-place edit
    local tmp="${STATE_FILE}.tmp"
    sed "s|^${key}=.*|${key}=${val}|" "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"
  else
    echo "${key}=${val}" >> "$STATE_FILE"
  fi
}

state_unset() {
  local key="$1"
  [[ -f "$STATE_FILE" ]] || return 0
  local tmp="${STATE_FILE}.tmp"
  grep -vE "^${key}=" "$STATE_FILE" > "$tmp" 2>/dev/null || true
  mv "$tmp" "$STATE_FILE"
}

namespace_for_env() {
  case "$1" in
    test) echo "$RELEASE_TEST_NS" ;;
    prod) echo "$RELEASE_PROD_NS" ;;
    *) die "Unknown env: $1 (use test|prod|all|infra)" ;;
  esac
}

release_for_env() {
  case "$1" in
    test) echo "$RELEASE_TEST_NAME" ;;
    prod) echo "$RELEASE_PROD_NAME" ;;
    *) die "Unknown env: $1" ;;
  esac
}

values_for_env() {
  case "$1" in
    test) echo "$RELEASE_TEST_VALUES" ;;
    prod) echo "$RELEASE_PROD_VALUES" ;;
    *) die "Unknown env: $1" ;;
  esac
}
