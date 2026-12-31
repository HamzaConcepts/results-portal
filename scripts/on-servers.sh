#!/usr/bin/env bash
# Usage: scripts/on-servers.sh <command or @file> <text that proves success>
# Runs a command on each server in the scale set, one at a time. Stops at the first failure.
set -euo pipefail
: "${AZURE_RG:?}" "${AZURE_VMSS:?}"

MODE=$(az vmss show -g "$AZURE_RG" -n "$AZURE_VMSS" --query orchestrationMode -o tsv | tr -d '\r')
if [ "$MODE" = Flexible ]; then
  SERVERS=$(az vm list -g "$AZURE_RG" \
    --query "[?virtualMachineScaleSet.id && ends_with(virtualMachineScaleSet.id, '/$AZURE_VMSS')].name" -o tsv | tr -d '\r')
else
  SERVERS=$(az vmss list-instances -g "$AZURE_RG" -n "$AZURE_VMSS" --query '[].instanceId' -o tsv | tr -d '\r')
fi
[ -n "$SERVERS" ] || { echo "No servers found" >&2; exit 1; }

run_on() {
  if [ "$MODE" = Flexible ]; then
    az vm run-command invoke -g "$AZURE_RG" -n "$1" --command-id RunShellScript \
      --scripts "$2" --query 'value[0].message' -o tsv
  else
    az vmss run-command invoke -g "$AZURE_RG" -n "$AZURE_VMSS" --instance-id "$1" \
      --command-id RunShellScript --scripts "$2" --query 'value[0].message' -o tsv
  fi
}

for SERVER in $SERVERS; do
  echo "--- $SERVER"
  # Azure allows one command per server at a time, so wait if the other pipeline is busy.
  for TRY in 1 2 3 4 5 6; do
    if OUT=$(run_on "$SERVER" "$1" 2>&1 < /dev/null); then break; fi
    echo "Attempt $TRY: ${OUT##*$'\n'}"
    [ "$TRY" -lt 6 ] || exit 1
    sleep "${DELAY:-30}"
  done
  echo "$OUT" | tail -n 25
  if [[ $OUT != *"$2"* ]]; then
    echo "Stopped: $SERVER did not succeed" >&2
    exit 1
  fi
done
