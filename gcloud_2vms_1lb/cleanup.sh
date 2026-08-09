#!/usr/bin/env bash
# hackajob.co challenge cleanup: deletes every resource created by create_lb.sh.
#
# GCP has no single "resource group" like Azure, so each resource type is
# deleted individually, in dependency order (forwarding rule and address
# before the target pool they reference; target pool before the health check
# and instances it references).
set -euo pipefail

REGION="us-central1"
ZONE="us-central1-a"
FIREWALL_HTTP_NAME="hackajob-lb-allow-http"
FIREWALL_SSH_NAME="hackajob-lb-allow-ssh"
HEALTH_CHECK_NAME="hackajob-lb-hc"
TARGET_POOL_NAME="hackajob-lb"
ADDRESS_NAME="hackajob-lb-ip"
FORWARDING_RULE_NAME="hackajob-lb"

if ! command -v gcloud &>/dev/null; then
  echo "[error] gcloud CLI not found on PATH — install it first, then re-run this script." >&2
  exit 1
fi

if [[ -z "$(gcloud auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null)" ]]; then
  echo "[error] not logged in to gcloud — run 'gcloud init' first, then re-run this script." >&2
  exit 1
fi

echo "About to delete the following hackajob-lb resources:"
echo "  - forwarding rule: $FORWARDING_RULE_NAME ($REGION)"
echo "  - address:         $ADDRESS_NAME ($REGION)"
echo "  - target pool:     $TARGET_POOL_NAME ($REGION)"
echo "  - health check:    $HEALTH_CHECK_NAME"
echo "  - instances:       hackajob-vm-1, hackajob-vm-2 ($ZONE)"
echo "  - firewall rules:  $FIREWALL_HTTP_NAME, $FIREWALL_SSH_NAME"
echo ""

read -r -p "Type 'hackajob-lb' to confirm deletion: " CONFIRM
if [[ "$CONFIRM" != "hackajob-lb" ]]; then
  echo "Confirmation did not match — aborting, nothing deleted."
  exit 1
fi

gcloud compute forwarding-rules delete "$FORWARDING_RULE_NAME" --region="$REGION" --quiet 2>/dev/null \
  || echo "[skip] forwarding rule $FORWARDING_RULE_NAME already gone"
gcloud compute addresses delete "$ADDRESS_NAME" --region="$REGION" --quiet 2>/dev/null \
  || echo "[skip] address $ADDRESS_NAME already gone"
gcloud compute target-pools delete "$TARGET_POOL_NAME" --region="$REGION" --quiet 2>/dev/null \
  || echo "[skip] target pool $TARGET_POOL_NAME already gone"
gcloud compute http-health-checks delete "$HEALTH_CHECK_NAME" --quiet 2>/dev/null \
  || echo "[skip] health check $HEALTH_CHECK_NAME already gone"
gcloud compute instances delete hackajob-vm-1 hackajob-vm-2 --zone="$ZONE" --quiet 2>/dev/null \
  || echo "[skip] one or both VMs already gone"
gcloud compute firewall-rules delete "$FIREWALL_HTTP_NAME" "$FIREWALL_SSH_NAME" --quiet 2>/dev/null \
  || echo "[skip] one or both firewall rules already gone"

echo ""
echo "Cleanup complete (or resources were already gone)."
