#!/usr/bin/env bash
# hackajob.co challenge: Load Balancer "hackajob-lb" fronting VMs
# "hackajob-vm-1" and "hackajob-vm-2".
#
# Paste into the hackajob.co monitored terminal AFTER `az login`.
# Do not run this file locally — it targets your real Azure account.
set -euo pipefail

RESOURCE_GROUP="hackajob-rg"
LOCATION="eastus"
LB_NAME="hackajob-lb"
VNET_NAME="hackajob-vnet"
SUBNET_NAME="hackajob-subnet"
NSG_NAME="hackajob-nsg"
FRONTEND_NAME="hackajob-lb-frontend"
BACKEND_POOL_NAME="hackajob-lb-backend"
PROBE_NAME="hackajob-lb-probe"
RULE_NAME="hackajob-lb-rule"
PUBLIC_IP_NAME="hackajob-lb-ip"

# 1. Resource group — one group holds everything, so cleanup is one command
az group create \
  --name "$RESOURCE_GROUP" \
  --location "$LOCATION"

# 2. Virtual network + subnet the VMs/LB will live in
az network vnet create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$VNET_NAME" \
  --address-prefix 10.0.0.0/16 \
  --subnet-name "$SUBNET_NAME" \
  --subnet-prefix 10.0.0.0/24

# 3. Public IP for the load balancer's frontend (Standard SKU, matches LB SKU below)
az network public-ip create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$PUBLIC_IP_NAME" \
  --sku Standard \
  --allocation-method Static

# 4. The load balancer itself — this creates the frontend IP config + an empty backend pool
az network lb create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$LB_NAME" \
  --sku Standard \
  --public-ip-address "$PUBLIC_IP_NAME" \
  --frontend-ip-name "$FRONTEND_NAME" \
  --backend-pool-name "$BACKEND_POOL_NAME"

# 5. Health probe — the LB needs this to know which backend VMs are healthy
az network lb probe create \
  --resource-group "$RESOURCE_GROUP" \
  --lb-name "$LB_NAME" \
  --name "$PROBE_NAME" \
  --protocol tcp \
  --port 80

# 6. Load balancing rule — routes frontend:80 traffic to backend pool members on port 80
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

# 7. Network security group allowing SSH (22) and HTTP (80) to the VMs
az network nsg create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$NSG_NAME"

az network nsg rule create \
  --resource-group "$RESOURCE_GROUP" \
  --nsg-name "$NSG_NAME" \
  --name allow-ssh \
  --priority 100 \
  --destination-port-ranges 22 \
  --protocol Tcp \
  --access Allow

az network nsg rule create \
  --resource-group "$RESOURCE_GROUP" \
  --nsg-name "$NSG_NAME" \
  --name allow-http \
  --priority 110 \
  --destination-port-ranges 80 \
  --protocol Tcp \
  --access Allow

# 8. One NIC per VM, each joined to the LB's backend pool at creation time —
#    this is what actually puts the VM "in" the load balancer.
az network nic create \
  --resource-group "$RESOURCE_GROUP" \
  --name hackajob-vm-1-nic \
  --vnet-name "$VNET_NAME" \
  --subnet "$SUBNET_NAME" \
  --network-security-group "$NSG_NAME" \
  --lb-name "$LB_NAME" \
  --lb-address-pools "$BACKEND_POOL_NAME"

az network nic create \
  --resource-group "$RESOURCE_GROUP" \
  --name hackajob-vm-2-nic \
  --vnet-name "$VNET_NAME" \
  --subnet "$SUBNET_NAME" \
  --network-security-group "$NSG_NAME" \
  --lb-name "$LB_NAME" \
  --lb-address-pools "$BACKEND_POOL_NAME"

# 9. The two VMs, each attached to its pre-wired NIC.
#    Full image URN used instead of an alias (e.g. Ubuntu2204) since alias
#    availability depends on the az CLI version installed in the grading container.
az vm create \
  --resource-group "$RESOURCE_GROUP" \
  --name hackajob-vm-1 \
  --nics hackajob-vm-1-nic \
  --image "Canonical:0001-com-ubuntu-server-jammy:22_04-lts-gen2:latest" \
  --admin-username azureuser \
  --generate-ssh-keys \
  --size Standard_B1s

az vm create \
  --resource-group "$RESOURCE_GROUP" \
  --name hackajob-vm-2 \
  --nics hackajob-vm-2-nic \
  --image "Canonical:0001-com-ubuntu-server-jammy:22_04-lts-gen2:latest" \
  --admin-username azureuser \
  --generate-ssh-keys \
  --size Standard_B1s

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
