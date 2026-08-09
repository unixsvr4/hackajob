#!/usr/bin/env bash
# hackajob.co challenge cleanup: deletes every resource created by create_lb.sh.
#
# Run this in the SAME monitored hackajob.co terminal, 5-10 minutes after the
# challenge is confirmed complete, per the challenge's own instructions.
# Do not run this locally — it targets your real Azure account.
set -euo pipefail

RESOURCE_GROUP="hackajob-rg"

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

echo "Deletion requested (--no-wait). Poll status with:"
echo "  az group exists --name $RESOURCE_GROUP"
echo "It should print 'false' once deletion has finished."
