#!/usr/bin/env bash
# Daily watcher for RDS 7-day stop limit and post-upgrade recovery.
#
# AWS auto-starts stopped RDS after 7 days (data preserved).
#
# Usage:
#   ./rds-watch.sh
#   ./rds-watch.sh --auto-start
#   ./rds-watch.sh --auto-start --env test
#
# Cron (daily 8am):
#   0 8 * * * /path/to/eks/scripts/rds-watch.sh --auto-start >> /path/to/eks/scripts/rds-watch.log 2>&1
#
set -euo pipefail
source "$(dirname "$0")/lib.sh"

AUTO_START=false
ENV="all"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --auto-start) AUTO_START=true; shift ;;
    --env) ENV="${2:-all}"; shift 2 ;;
    --env=*) ENV="${1#*=}"; shift ;;
    *) shift ;;
  esac
done

log() {
  local line="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
  echo "$line"
  echo "$line" >> "$LOG_FILE"
}

log "=== RDS 7-day watch ==="

RDS_STATUS=$(get_rds_status)
log "RDS '$RDS_INSTANCE_ID' status: $RDS_STATUS"

STOPPED_AT=$(state_get RDS_STOPPED_AT)
if [[ -n "$STOPPED_AT" ]]; then
  # days since stop (GNU date or BSD date)
  NOW_EPOCH=$(date +%s)
  STOP_EPOCH=$(date -d "$STOPPED_AT" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%S" "${STOPPED_AT%%+*}" +%s 2>/dev/null || echo 0)
  if [[ "$STOP_EPOCH" -gt 0 ]]; then
    DAYS_STOPPED=$(( (NOW_EPOCH - STOP_EPOCH) / 86400 ))
    DAYS_LEFT=$(( RDS_MAX_STOP_DAYS - DAYS_STOPPED ))
    log "RDS stopped ~${DAYS_STOPPED} days. ~${DAYS_LEFT} days until AWS auto-start."
    if [[ "$DAYS_LEFT" -le 1 && "$RDS_STATUS" == "stopped" ]]; then
      log "WARNING: AWS will auto-start RDS within 24h (7-day limit). Data preserved."
    fi
  fi
fi

# Detect AWS auto-start
if [[ -n "$STOPPED_AT" && "$RDS_STATUS" =~ ^(starting|available|upgrading|modifying)$ ]]; then
  log "RDS was stopped by us but is now '$RDS_STATUS' — likely AWS auto-start."
  state_set RDS_AUTO_STARTED_AT "$(date -Iseconds)"
  state_unset RDS_STOPPED_AT
fi

case "$RDS_STATUS" in
  starting|upgrading|modifying|backing-up)
    log "RDS maintenance in progress. Re-run when status=available."
    exit 0
    ;;
  stopped)
    log "RDS still stopped. No action."
    exit 0
    ;;
  available)
    DB_HOST=$(get_rds_endpoint)
    log "RDS available at $DB_HOST"
    if $AUTO_START; then
      STOPPED_TEST=$(state_get STOPPED_test)
      STOPPED_PROD=$(state_get STOPPED_prod)
      AUTO_STARTED=$(state_get RDS_AUTO_STARTED_AT)
      if [[ -n "$STOPPED_AT" || -n "$AUTO_STARTED" || -n "$STOPPED_TEST" || -n "$STOPPED_PROD" ]]; then
        log "Auto-starting apps (env=$ENV) ..."
        "$SCRIPT_DIR/start.sh" "$ENV"
        state_set LAST_AUTO_RESTORE "$(date -Iseconds)"
        log "Auto-restore finished."
      else
        log "RDS available but no stop state — skipping auto app start."
      fi
    else
      log "RDS ready. Start manually: ./start.sh $ENV"
    fi
    exit 0
    ;;
  *)
    log "Unhandled RDS status: $RDS_STATUS"
    exit 1
    ;;
esac
