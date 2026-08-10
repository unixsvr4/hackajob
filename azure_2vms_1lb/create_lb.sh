#!/usr/bin/env bash
# hackajob.co challenge: Load Balancer "hackajob-lb" fronting VMs
# "hackajob-vm-1" and "hackajob-vm-2".
#
# Paste into the hackajob.co monitored terminal AFTER `az login`.
# Do not run this file locally — it targets your real Azure account.
#
# SAFE TO RE-RUN: every step checks whether its resource already exists
# before creating it, so re-running after a partial failure picks up where
# it left off instead of erroring on "already exists".
#
# Region/quota history, all hit live on 2026-08-09 — see README's "Known
# gotcha" for the full trail: `az vm create` first failed SkuNotAvailable
# for Standard_B1s/B2s in eastus; a size-fallback loop was added. Then a
# fresh run exhausted ALL SIX candidate sizes in eastus, then ALL SIX again
# in eastus2 — so the script also loops over LOCATIONS automatically now.
# Then a minimal single-VM test with NO custom networking (ruling out this
# script's NIC/VNet setup) failed identically even with Azure's own default
# size choice, in a third region (centralus) — which pointed at something
# account-level rather than real capacity. `az vm list-usage` (which should
# return dozens of quota entries for a normal subscription) came back an
# empty `[]`, and `az provider show --namespace Microsoft.Compute` showed
# `NotRegistered`. Registering it was a real, necessary fix (now automated
# below) but NOT sufficient by itself — the exact same SkuNotAvailable error
# persisted afterward, meaning there's likely still a 0-quota vCPU limit
# needing a Portal-side "Usage + quotas → Request increase", which no
# script can fix. Keep the region/size fallback AND the RP-registration
# check; both are real prerequisites even though neither fully explains
# every failure seen.
set -euo pipefail

RESOURCE_GROUP_PREFIX="hackajob-rg"
# eastus/westus tried first (closer/lower-latency for this user than
# Sweden); swedencentral last, as a confirmed-working fallback rather than
# the first choice — it's the only region confirmed live on 2026-08-09 to
# actually have capacity for this subscription (see README's "Known
# gotcha"), but US regions are preferred when they happen to have room too.
LOCATIONS=(eastus westus centralus westus2 southcentralus eastus2 westus3 northcentralus canadacentral swedencentral)
# Standard_B2ats_v2 (Ampere Altra, ARM-based burstable) confirmed working
# live in swedencentral for this subscription — none of the original 6
# x86 sizes ever succeeded in any region tried. Kept as a single-element
# list rather than reverting to a longer guess-list, now that there's an
# actual confirmed-working size instead of speculation.
CANDIDATE_SIZES=(Standard_B2ats_v2)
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

# 0.5. Confirm the resource providers this challenge needs are registered.
#      A fresh subscription can have Microsoft.Compute sitting at
#      NotRegistered by default — this silently breaks every VM deployment
#      with a confusing SkuNotAvailable error instead of a clear "provider
#      not registered" message (see README's "Known gotcha" for the live
#      trail that found this). Checked and auto-registered up front instead
#      of discovering it many failed VM-creation attempts later.
for provider in Microsoft.Compute Microsoft.Network; do
  state="$(az provider show --namespace "$provider" --query registrationState -o tsv 2>/dev/null || echo "Unknown")"
  if [[ "$state" == "Registered" ]]; then
    echo "[ok] resource provider $provider is registered"
    continue
  fi

  echo "[info] resource provider $provider is '$state' — registering (this can take a few minutes)..."
  az provider register --namespace "$provider"
  until [[ "$(az provider show --namespace "$provider" --query registrationState -o tsv)" == "Registered" ]]; do
    echo "  still registering $provider..."
    sleep 15
  done
  echo "[ok] $provider registered"
done

# One VM's size-fallback loop for the current $RESOURCE_GROUP/$LOCATION.
# az vm create's exit status is the condition of an `if`, so `set -e` does
# not abort the script on a SkuNotAvailable failure — it just moves on to
# the next candidate size, and ultimately returns 1 so provision_region()
# can move on to the next region instead of aborting the whole script.
create_vm() {
  local vm_name="$1"
  local nic_name="$2"

  if az vm show --resource-group "$RESOURCE_GROUP" --name "$vm_name" &>/dev/null; then
    echo "[skip] VM $vm_name already exists"
    return 0
  fi

  # Zones are a finer-grained capacity pool than "no zone specified" — a
  # region can be out of capacity for the general pool while a specific
  # zone still has room, so each size also tries zones 1/2/3 before moving
  # to the next size. (Zones apply to the VM itself, not the NIC — NICs
  # aren't zonal resources in Azure, so no other resource needs changing to
  # support this.) This does multiply worst-case runtime considerably; see
  # README's "Known gotcha" for why it's worth it anyway.
  for size in "${CANDIDATE_SIZES[@]}"; do
    for zone in "" 1 2 3; do
      local zone_args=()
      local zone_label="no zone"
      if [[ -n "$zone" ]]; then
        zone_args=(--zone "$zone")
        zone_label="zone $zone"
      fi

      echo "[try] creating $vm_name with size $size ($zone_label) in $LOCATION..."
      if az vm create \
        --resource-group "$RESOURCE_GROUP" \
        --name "$vm_name" \
        --nics "$nic_name" \
        --image "Ubuntu2204" \
        --admin-username azureuser \
        --generate-ssh-keys \
        --size "$size" \
        "${zone_args[@]}"; then
        echo "[ok] $vm_name created with size $size ($zone_label) in $LOCATION"
        return 0
      else
        echo "[retry] size $size ($zone_label) unavailable for $vm_name in $LOCATION, trying next..."
      fi
    done
  done

  echo "[region-failed] every candidate size/zone combination failed for $vm_name in $LOCATION" >&2
  return 1
}

# Everything for one region: resource group through both VMs. Returns 1
# (without aborting the script, since it's always called inside an `if`) if
# either VM ran out of candidate sizes, so the caller can try the next
# region. Left-behind partial resource groups from a failed region are not
# auto-deleted — cleanup.sh discovers and removes every "hackajob-rg*" group
# regardless of which regions were tried, so nothing needs manual tracking.
provision_region() {
  RESOURCE_GROUP="${RESOURCE_GROUP_PREFIX}-${LOCATION}"

  # 1. Resource group — one group holds everything, so cleanup is one command
  if az group show --name "$RESOURCE_GROUP" &>/dev/null; then
    echo "[skip] resource group $RESOURCE_GROUP already exists"
  else
    az group create --name "$RESOURCE_GROUP" --location "$LOCATION"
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
    az network nsg create --resource-group "$RESOURCE_GROUP" --name "$NSG_NAME"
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

  # 9. The two VMs. Image alias "Ubuntu2204" confirmed available in this
  #    grading container's az CLI. Each call explicit in an `if` so a
  #    size-exhaustion failure returns from this function (next region)
  #    instead of aborting the whole script via set -e.
  if ! create_vm hackajob-vm-1 hackajob-vm-1-nic; then
    return 1
  fi
  if ! create_vm hackajob-vm-2 hackajob-vm-2-nic; then
    return 1
  fi
  return 0
}

# Try each region in turn until one has capacity for both VMs.
SUCCESS=0
for LOCATION in "${LOCATIONS[@]}"; do
  echo ""
  echo "=== Trying region: $LOCATION ==="
  if provision_region; then
    SUCCESS=1
    break
  fi
  echo "[info] $LOCATION didn't have capacity for both VMs — trying the next region (leftover partial resources in $RESOURCE_GROUP are fine; cleanup.sh removes every hackajob-rg* group)"
done

if [[ "$SUCCESS" -ne 1 ]]; then
  echo "" >&2
  echo "[error] none of (${LOCATIONS[*]}) had capacity for both VMs across all candidate sizes." >&2
  echo "        Add more regions to LOCATIONS, or more sizes to CANDIDATE_SIZES, and re-run — it's idempotent." >&2
  exit 1
fi

# --- Verification ---
echo ""
echo "=== Succeeded in $LOCATION (resource group: $RESOURCE_GROUP) ==="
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
# of finishing. Run cleanup.sh (in this same directory) in the hackajob terminal
# — it discovers and deletes every "hackajob-rg*" group, including any
# partial ones left behind by regions that didn't work out above.
