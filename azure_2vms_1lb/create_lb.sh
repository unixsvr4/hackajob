#!/usr/bin/env bash
# hackajob.co challenge: Load Balancer "hackajob-lb" fronting VMs
# "hackajob-vm-1" and "hackajob-vm-2".
#
# Paste into the hackajob.co monitored terminal AFTER `az login`.
# Do not run this file locally — it targets your real Azure account.
#
# SAFE TO RE-RUN: every step checks whether its resource already exists
# before creating it, so re-running after a partial failure picks up where
# it left off instead of erroring on "already exists". VM creation also
# auto-retries across CANDIDATE_SIZES if a size hits SkuNotAvailable
# (capacity issue hit on 2026-08-09 with both Standard_B1s and Standard_B2s
# in eastus).
set -euo pipefail

RESOURCE_GROUP="hackajob-rg"
LOCATION="eastus"
# Standard_B1s AND Standard_B2s both hit SkuNotAvailable (capacity, not quota) in eastus
# on 2026-08-09 — broader B-series capacity pressure in this region, not one bad SKU.
# create_vm() below tries each of these in order per VM until one has capacity.
CANDIDATE_SIZES=(Standard_DS1_v2 Standard_D2s_v3 Standard_A2_v2 Standard_B1ms Standard_B2s Standard_B1s)
LB_NAME="hackajob-lb"
VNET_NAME="hackajob-vnet"
SUBNET_NAME="hackajob-subnet"
NSG_NAME="hackajob-nsg"
FRONTEND_NAME="hackajob-lb-frontend"
BACKEND_POOL_NAME="hackajob-lb-backend"
PROBE_NAME="hackajob-lb-probe"
RULE_NAME="hackajob-lb-rule"
PUBLIC_IP_NAME="hackajob-lb-ip"

# 0. Confirm the CLI is installed and logged in before touching anything —
#    every step below assumes a valid session; fail fast with a clear message
#    instead of letting the first `az network ...` call die on a cryptic
#    "Please run 'az login'" partway through.
if ! command -v az &>/dev/null; then
  echo "[error] az CLI not found on PATH — install it first, then re-run this script." >&2
  exit 1
fi

if ! az account show &>/dev/null; then
  echo "[error] not logged in to Azure — run 'az login' first (device-code flow, since this is a headless session), then re-run this script." >&2
  exit 1
fi

echo "[ok] logged in as $(az account show --query user.name -o tsv) (subscription: $(az account show --query name -o tsv))"

# 1. Resource group — one group holds everything, so cleanup is one command
if az group show --name "$RESOURCE_GROUP" &>/dev/null; then
  echo "[skip] resource group $RESOURCE_GROUP already exists"
else
  az group create \
    --name "$RESOURCE_GROUP" \
    --location "$LOCATION"
fi

# 2. Virtual network + subnet the VMs/LB will live in
if az network vnet show --resource-group "$RESOURCE_GROUP" --name "$VNET_NAME" &>/dev/null; then
  echo "[skip] vnet $VNET_NAME already exists"
else
  az network vnet create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$VNET_NAME" \
    --address-prefix 10.0.0.0/16 \
    --subnet-name "$SUBNET_NAME" \
    --subnet-prefix 10.0.0.0/24
fi

# 3. Public IP for the load balancer's frontend (Standard SKU, matches LB SKU below)
if az network public-ip show --resource-group "$RESOURCE_GROUP" --name "$PUBLIC_IP_NAME" &>/dev/null; then
  echo "[skip] public IP $PUBLIC_IP_NAME already exists"
else
  az network public-ip create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$PUBLIC_IP_NAME" \
    --sku Standard \
    --allocation-method Static
fi

# 4. The load balancer itself — this creates the frontend IP config + an empty backend pool
if az network lb show --resource-group "$RESOURCE_GROUP" --name "$LB_NAME" &>/dev/null; then
  echo "[skip] load balancer $LB_NAME already exists"
else
  az network lb create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$LB_NAME" \
    --sku Standard \
    --public-ip-address "$PUBLIC_IP_NAME" \
    --frontend-ip-name "$FRONTEND_NAME" \
    --backend-pool-name "$BACKEND_POOL_NAME"
fi

# 5. Health probe — the LB needs this to know which backend VMs are healthy
if az network lb probe show --resource-group "$RESOURCE_GROUP" --lb-name "$LB_NAME" --name "$PROBE_NAME" &>/dev/null; then
  echo "[skip] probe $PROBE_NAME already exists"
else
  az network lb probe create \
    --resource-group "$RESOURCE_GROUP" \
    --lb-name "$LB_NAME" \
    --name "$PROBE_NAME" \
    --protocol tcp \
    --port 80
fi

# 6. Load balancing rule — routes frontend:80 traffic to backend pool members on port 80
if az network lb rule show --resource-group "$RESOURCE_GROUP" --lb-name "$LB_NAME" --name "$RULE_NAME" &>/dev/null; then
  echo "[skip] rule $RULE_NAME already exists"
else
  az network lb rule create \
    --resource-group "$RESOURCE_GROUP" \
    --lb-name "$LB_NAME" \
    --name "$RULE_NAME" \
    --protocol tcp \
    --frontend-port 80 \
    --backend-port 80 \
    --frontend-ip-name "$FRONTEND_NAME" \
    --backend-pool-name "$BACKEND_POOL_NAME" \
    --probe-name "$PROBE_NAME"
fi

# 7. Network security group allowing SSH (22) and HTTP (80) to the VMs
if az network nsg show --resource-group "$RESOURCE_GROUP" --name "$NSG_NAME" &>/dev/null; then
  echo "[skip] NSG $NSG_NAME already exists"
else
  az network nsg create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$NSG_NAME"
fi

if az network nsg rule show --resource-group "$RESOURCE_GROUP" --nsg-name "$NSG_NAME" --name allow-ssh &>/dev/null; then
  echo "[skip] NSG rule allow-ssh already exists"
else
  az network nsg rule create \
    --resource-group "$RESOURCE_GROUP" \
    --nsg-name "$NSG_NAME" \
    --name allow-ssh \
    --priority 100 \
    --destination-port-ranges 22 \
    --protocol Tcp \
    --access Allow
fi

if az network nsg rule show --resource-group "$RESOURCE_GROUP" --nsg-name "$NSG_NAME" --name allow-http &>/dev/null; then
  echo "[skip] NSG rule allow-http already exists"
else
  az network nsg rule create \
    --resource-group "$RESOURCE_GROUP" \
    --nsg-name "$NSG_NAME" \
    --name allow-http \
    --priority 110 \
    --destination-port-ranges 80 \
    --protocol Tcp \
    --access Allow
fi

# 8. One NIC per VM, each joined to the LB's backend pool at creation time —
#    this is what actually puts the VM "in" the load balancer.
if az network nic show --resource-group "$RESOURCE_GROUP" --name hackajob-vm-1-nic &>/dev/null; then
  echo "[skip] NIC hackajob-vm-1-nic already exists"
else
  az network nic create \
    --resource-group "$RESOURCE_GROUP" \
    --name hackajob-vm-1-nic \
    --vnet-name "$VNET_NAME" \
    --subnet "$SUBNET_NAME" \
    --network-security-group "$NSG_NAME" \
    --lb-name "$LB_NAME" \
    --lb-address-pools "$BACKEND_POOL_NAME"
fi

if az network nic show --resource-group "$RESOURCE_GROUP" --name hackajob-vm-2-nic &>/dev/null; then
  echo "[skip] NIC hackajob-vm-2-nic already exists"
else
  az network nic create \
    --resource-group "$RESOURCE_GROUP" \
    --name hackajob-vm-2-nic \
    --vnet-name "$VNET_NAME" \
    --subnet "$SUBNET_NAME" \
    --network-security-group "$NSG_NAME" \
    --lb-name "$LB_NAME" \
    --lb-address-pools "$BACKEND_POOL_NAME"
fi

# 9. The two VMs, each attached to its pre-wired NIC.
#    Image alias "Ubuntu2204" confirmed available in this grading container's az CLI.
#    create_vm tries each size in CANDIDATE_SIZES until one has capacity in $LOCATION —
#    az vm create's exit status is the condition of an `if`, so `set -e` does not abort
#    the script on a SkuNotAvailable failure; it just moves on to the next candidate.
create_vm() {
  local vm_name="$1"
  local nic_name="$2"

  if az vm show --resource-group "$RESOURCE_GROUP" --name "$vm_name" &>/dev/null; then
    echo "[skip] VM $vm_name already exists"
    return 0
  fi

  for size in "${CANDIDATE_SIZES[@]}"; do
    echo "[try] creating $vm_name with size $size..."
    if az vm create \
      --resource-group "$RESOURCE_GROUP" \
      --name "$vm_name" \
      --nics "$nic_name" \
      --image "Ubuntu2204" \
      --admin-username azureuser \
      --generate-ssh-keys \
      --size "$size"; then
      echo "[ok] $vm_name created with size $size"
      return 0
    else
      echo "[retry] size $size unavailable for $vm_name, trying next candidate..."
    fi
  done

  echo "[error] all candidate sizes failed for $vm_name — check quota/region, or add more sizes to CANDIDATE_SIZES" >&2
  return 1
}

create_vm hackajob-vm-1 hackajob-vm-1-nic
create_vm hackajob-vm-2 hackajob-vm-2-nic

# --- Verification ---
echo "=== Load balancer ==="
az network lb show --resource-group "$RESOURCE_GROUP" --name "$LB_NAME" --output table

echo "=== Backend pool members ==="
az network lb address-pool show \
  --resource-group "$RESOURCE_GROUP" \
  --lb-name "$LB_NAME" \
  --name "$BACKEND_POOL_NAME" \
  --query "backendIPConfigurations[].id" -o tsv

echo "=== VMs ==="
az vm list --resource-group "$RESOURCE_GROUP" --output table

# --- Cleanup ---
# Per the challenge's own instructions, delete everything within 5-10 minutes
# of finishing. Run cleanup.sh (in this same directory) in the hackajob terminal.
