#!/usr/bin/env bash
# hackajob.co challenge: Load Balancer "hackajob-lb" fronting two f1-micro VM
# instances, "hackajob-vm-1" and "hackajob-vm-2", on Google Cloud Platform.
#
# Run this in a terminal AFTER `gcloud init` — the challenge explicitly
# requires logging in via a terminal (not just clicking around the Console
# UI) so the login itself is visible, not just the resulting resources.
# Do not run this unless you intend to create real, billed GCP resources.
#
# SAFE TO RE-RUN: every step checks whether its resource already exists
# before creating it, so re-running after a partial failure picks up where
# it left off instead of erroring on "already exists".
set -euo pipefail

REGION="us-central1"
ZONE="us-central1-a"
MACHINE_TYPE="f1-micro"
IMAGE_FAMILY="debian-12"
IMAGE_PROJECT="debian-cloud"
NETWORK_TAG="hackajob-lb"
FIREWALL_HTTP_NAME="hackajob-lb-allow-http"
FIREWALL_SSH_NAME="hackajob-lb-allow-ssh"
HEALTH_CHECK_NAME="hackajob-lb-hc"
TARGET_POOL_NAME="hackajob-lb"
ADDRESS_NAME="hackajob-lb-ip"
FORWARDING_RULE_NAME="hackajob-lb"

# Tiny Apache startup script so the load balancer has something to actually
# route to — without a backend answering on port 80, the health check never
# passes and the LB exists but never serves traffic (same reasoning as the
# probe/rule step in the Azure version of this challenge).
STARTUP_SCRIPT='#! /bin/bash
apt-get update
apt-get install -y apache2
echo "Hello from $(hostname)" > /var/www/html/index.html
systemctl restart apache2'

# 0. Confirm the CLI is installed and logged in with a default project set
#    before touching anything — fail fast with a clear message instead of
#    letting the first `gcloud compute ...` call die on a cryptic auth error.
if ! command -v gcloud &>/dev/null; then
  echo "[error] gcloud CLI not found on PATH — install the Google Cloud SDK first, then re-run this script." >&2
  exit 1
fi

if [[ -z "$(gcloud auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null)" ]]; then
  echo "[error] not logged in to gcloud — run 'gcloud init' first (this is the step the challenge wants to see happen in a terminal), then re-run this script." >&2
  exit 1
fi

PROJECT="$(gcloud config get-value project 2>/dev/null)"
if [[ -z "$PROJECT" || "$PROJECT" == "(unset)" ]]; then
  echo "[error] no default project set — run 'gcloud init' (or 'gcloud config set project <id>') first, then re-run this script." >&2
  exit 1
fi

ACCOUNT="$(gcloud auth list --filter=status:ACTIVE --format='value(account)')"

# Confirm this account actually has admin-level access on $PROJECT before
# touching anything. A stale/wrong default project (e.g. a leftover project
# from an earlier `gcloud init` run) passes every check above just fine but
# then fails opaquely with PERMISSION_DENIED on the first API-enable call
# below — hit live on 2026-08-09: `gcloud config get-value project` was
# returning a project this account had no role on at all, while the
# account's actual project (found via its project *number*, since the ID
# gcloud config had cached was wrong) showed roles/owner.
ROLES="$(gcloud projects get-iam-policy "$PROJECT" \
  --flatten="bindings[].members" \
  --filter="bindings.members:user:$ACCOUNT" \
  --format="value(bindings.role)" 2>/dev/null)"

if ! grep -qE '^roles/(owner|editor|serviceusage\.serviceUsageAdmin)$' <<<"$ROLES"; then
  echo "[error] $ACCOUNT has no owner/editor/serviceusage-admin role on project '$PROJECT' (found: ${ROLES:-none})." >&2
  echo "        This is usually the wrong default project, not a real permissions problem. List the projects" >&2
  echo "        this account actually owns with 'gcloud projects list', then 'gcloud config set project <id>'" >&2
  echo "        and re-run this script." >&2
  exit 1
fi

echo "[ok] logged in as $ACCOUNT (project: $PROJECT)"

# 1. Enable the Compute Engine API — idempotent, safe even if already enabled.
gcloud services enable compute.googleapis.com --quiet

# 2. Firewall rules — allow HTTP (80, for the LB + its health check) and SSH
#    (22) to any instance tagged $NETWORK_TAG.
if gcloud compute firewall-rules describe "$FIREWALL_HTTP_NAME" &>/dev/null; then
  echo "[skip] firewall rule $FIREWALL_HTTP_NAME already exists"
else
  gcloud compute firewall-rules create "$FIREWALL_HTTP_NAME" \
    --allow=tcp:80 \
    --target-tags="$NETWORK_TAG" \
    --source-ranges=0.0.0.0/0
fi

if gcloud compute firewall-rules describe "$FIREWALL_SSH_NAME" &>/dev/null; then
  echo "[skip] firewall rule $FIREWALL_SSH_NAME already exists"
else
  gcloud compute firewall-rules create "$FIREWALL_SSH_NAME" \
    --allow=tcp:22 \
    --target-tags="$NETWORK_TAG" \
    --source-ranges=0.0.0.0/0
fi

# 3. The two VM instances — f1-micro, tagged so the firewall rules can reach
#    them, each running the startup script above.
create_vm() {
  local vm_name="$1"

  if gcloud compute instances describe "$vm_name" --zone="$ZONE" &>/dev/null; then
    echo "[skip] VM $vm_name already exists"
    return 0
  fi

  gcloud compute instances create "$vm_name" \
    --zone="$ZONE" \
    --machine-type="$MACHINE_TYPE" \
    --image-family="$IMAGE_FAMILY" \
    --image-project="$IMAGE_PROJECT" \
    --tags="$NETWORK_TAG" \
    --metadata=startup-script="$STARTUP_SCRIPT"
  echo "[ok] $vm_name created"
}

create_vm hackajob-vm-1
create_vm hackajob-vm-2

# 4. Legacy HTTP health check — required by the target pool to know which
#    backend VMs are healthy (mirrors the Azure LB probe).
if gcloud compute http-health-checks describe "$HEALTH_CHECK_NAME" &>/dev/null; then
  echo "[skip] health check $HEALTH_CHECK_NAME already exists"
else
  gcloud compute http-health-checks create "$HEALTH_CHECK_NAME" \
    --port=80 \
    --request-path=/
fi

# 5. Target pool "hackajob-lb" — the backend pool the LB routes to.
if gcloud compute target-pools describe "$TARGET_POOL_NAME" --region="$REGION" &>/dev/null; then
  echo "[skip] target pool $TARGET_POOL_NAME already exists"
else
  gcloud compute target-pools create "$TARGET_POOL_NAME" \
    --region="$REGION" \
    --http-health-check="$HEALTH_CHECK_NAME"
fi

# add-instances is itself idempotent (re-adding an existing member is a
# no-op), so this runs unconditionally rather than needing its own check.
gcloud compute target-pools add-instances "$TARGET_POOL_NAME" \
  --region="$REGION" \
  --instances=hackajob-vm-1,hackajob-vm-2 \
  --instances-zone="$ZONE"

# 6. Static external IP for the load balancer's frontend.
if gcloud compute addresses describe "$ADDRESS_NAME" --region="$REGION" &>/dev/null; then
  echo "[skip] address $ADDRESS_NAME already exists"
else
  gcloud compute addresses create "$ADDRESS_NAME" --region="$REGION"
fi

# 7. Forwarding rule "hackajob-lb" — the actual load-balancer object; this is
#    what shows up under Network Services > Load Balancing in the Console.
if gcloud compute forwarding-rules describe "$FORWARDING_RULE_NAME" --region="$REGION" &>/dev/null; then
  echo "[skip] forwarding rule $FORWARDING_RULE_NAME already exists"
else
  gcloud compute forwarding-rules create "$FORWARDING_RULE_NAME" \
    --region="$REGION" \
    --ports=80 \
    --address="$ADDRESS_NAME" \
    --target-pool="$TARGET_POOL_NAME"
fi

# --- Verification ---
echo "=== Load balancer (forwarding rule) ==="
gcloud compute forwarding-rules describe "$FORWARDING_RULE_NAME" --region="$REGION"

echo "=== Target pool members ==="
gcloud compute target-pools describe "$TARGET_POOL_NAME" --region="$REGION" --format="value(instances)"

echo "=== VMs ==="
gcloud compute instances list --filter="name:(hackajob-vm-1 OR hackajob-vm-2)"

LB_IP="$(gcloud compute addresses describe "$ADDRESS_NAME" --region="$REGION" --format='value(address)')"
echo ""
echo "Load balancer IP: $LB_IP"
echo "curl http://$LB_IP once the instances finish booting + passing the health check (~1-2 min)."

# --- Cleanup ---
# Run cleanup.sh (in this same directory) when you're done, to avoid ongoing
# billing — see that script for exactly what it deletes.
