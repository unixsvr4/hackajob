#!/usr/bin/env bash
# hackajob.co challenge cleanup: deletes every resource created by create_lb.sh.
#
# Run this in the SAME monitored hackajob.co terminal, 5-10 minutes after the
# challenge is confirmed complete, per the challenge's own instructions.
# Do not run this locally — it targets your real Azure account.
#
# create_lb.sh's automatic region fallback names each attempt's resource
# group "hackajob-rg-<location>" (falling back through multiple regions when
# one is capacity-exhausted can leave partial groups behind in regions that
# didn't work out) — this discovers and deletes every group whose name
# starts with "hackajob-rg" (covering both that pattern and the older plain
# "hackajob-rg" name from before the region fallback existed), not just one
# fixed name.
set -euo pipefail

if ! command -v az &>/dev/null; then
  echo "[error] az CLI not found on PATH — install it first, then re-run this script." >&2
  exit 1
fi

if ! az account show &>/dev/null; then
  echo "[error] not logged in to Azure — run 'az login' first, then re-run this script." >&2
  exit 1
fi

# Captured to a temp file rather than via process substitution
# (`< <(az ...)`) — az's Python interpreter can print a noisy (usually
# harmless, but occasionally output-truncating) "BrokenPipeError ... while
# flushing sys.stdout" if the reading side of that pipe closes a moment
# before Python's shutdown flush finishes. A plain file redirect has no
# reader racing the writer, so it can't hit that.
RG_NAMES_FILE="$(mktemp)"
trap 'rm -f "$RG_NAMES_FILE"' EXIT
az group list --query "[?starts_with(name, 'hackajob-rg')].name" -o tsv > "$RG_NAMES_FILE"

# Read into the array with a plain `while read` loop, not `mapfile`/
# `readarray` — those are bash 4+ builtins, and macOS ships bash 3.2 as
# /bin/bash (frozen since 2007 over GPLv3 licensing, never updated). If
# `bash cleanup.sh` resolves to that instead of a newer bash on PATH,
# `mapfile` fails with "command not found" (exit 127) before printing
# anything useful — silently enough to look like the script did nothing.
#
# Named RG_NAMES, not GROUPS: `GROUPS` is a bash *special* array variable
# (auto-populated with the current user's real Unix group IDs, like `$UID`)
# — assigning to it doesn't work the way a normal variable would, so a
# script using that name would silently iterate over the wrong thing
# entirely (this was caught by testing, not by inspection).
RG_NAMES=()
while IFS= read -r line; do
  [[ -n "$line" ]] && RG_NAMES+=("$line")
done < "$RG_NAMES_FILE"

if [[ "${#RG_NAMES[@]}" -eq 0 ]]; then
  echo "No hackajob-rg* resource groups found — nothing to delete."
  exit 0
fi

echo "About to delete ${#RG_NAMES[@]} resource group(s) and everything in them:"
for g in "${RG_NAMES[@]}"; do
  az group show --name "$g" --query "{name:name, location:location}" -o table
  az resource list --resource-group "$g" --query "[].{Name:name, Type:type}" -o table
done

read -r -p "Type 'delete' to confirm deletion of all ${#RG_NAMES[@]} group(s) above: " CONFIRM
if [[ "$CONFIRM" != "delete" ]]; then
  echo "Confirmation did not match — aborting, nothing deleted."
  exit 1
fi

# Deletes each resource group and everything inside it: the LB, both VMs,
# both NICs, both NIC-attached OS disks, the NSG, the VNet/subnet, and the
# public IP.
for g in "${RG_NAMES[@]}"; do
  az group delete --name "$g" --yes --no-wait
done

echo "Deletion requested for all groups (--no-wait). A group with a Load"
echo "Balancer + NICs + VNet typically takes a few minutes (sometimes"
echo "longer) to fully delete. Waiting for all of them to be gone..."

for g in "${RG_NAMES[@]}"; do
  until [[ "$(az group exists --name "$g")" == "false" ]]; do
    echo "  still deleting $g..."
    sleep 15
  done
  echo "'$g' fully deleted."
done

echo "All hackajob-rg* resource groups deleted."
