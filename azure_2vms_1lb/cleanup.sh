#!/usr/bin/env bash
# hackajob.co challenge cleanup: deletes every resource created by create_lb.sh.
#
# Run this in the SAME monitored hackajob.co terminal, 5-10 minutes after the
# challenge is confirmed complete, per the challenge's own instructions.
# Do not run this locally — it targets your real Azure account.
set -euo pipefail

RESOURCE_GROUP="hackajob-rg"

if ! command -v az &>/dev/null; then
  echo "[error] az CLI not found on PATH — install it first, then re-run this script." >&2
  exit 1
fi

if ! az account show &>/dev/null; then
  echo "[error] not logged in to Azure — run 'az login' first, then re-run this script." >&2
  exit 1
fi

echo "About to delete resource group '$RESOURCE_GROUP' and everything in it:"
az group show --name "$RESOURCE_GROUP" --query "{name:name, location:location}" -o table
az resource list --resource-group "$RESOURCE_GROUP" --query "[].{Name:name, Type:type}" -o table

read -r -p "Type the resource group name to confirm deletion: " CONFIRM
if [[ "$CONFIRM" != "$RESOURCE_GROUP" ]]; then
  echo "Confirmation did not match '$RESOURCE_GROUP' — aborting, nothing deleted."
  exit 1
fi

# Deletes the resource group and everything inside it in one call:
# the LB, both VMs, both NICs, both NIC-attached OS disks, the NSG,
# the VNet/subnet, and the public IP.
az group delete --name "$RESOURCE_GROUP" --yes --no-wait

echo "Deletion requested (--no-wait). A group with a Load Balancer + NICs + VNet"
echo "typically takes a few minutes (sometimes longer) to fully delete."
echo "Waiting for '$RESOURCE_GROUP' to be gone..."

until [[ "$(az group exists --name "$RESOURCE_GROUP")" == "false" ]]; do
  echo "  still deleting..."
  sleep 15
done

echo "'$RESOURCE_GROUP' fully deleted."
