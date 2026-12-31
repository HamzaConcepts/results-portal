#!/usr/bin/env bash
# One-time setup. Run it in Azure Cloud Shell (Bash), which is already signed in.
# First publish an image: "bash scripts/publish.sh" in the Codespace.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077

RG=${AZURE_RG:-rg-results-portal-live}
VMSS=${AZURE_VMSS:-portal-vmss}
IMAGE=docker.io/${DH:-hamzaasif684}/results-portal:live

az account show --query '{subscription:name}' -o table
LOCATION=$(az group show -n "$RG" --query location -o tsv)
az vmss show -g "$RG" -n "$VMSS" --query name -o tsv > /dev/null
curl -fsS -o /dev/null "https://hub.docker.com/v2/repositories/${DH:-hamzaasif684}/results-portal/tags/live" || {
  echo "No public image found on Docker Hub. Run scripts/publish.sh in the Codespace first." >&2; exit 1; }

echo "Storage for marks and the release setting"
az provider register --namespace Microsoft.Storage --wait
STORAGE=$(az storage account list -g "$RG" --query "[?starts_with(name, 'resultsportal')].name | [0]" -o tsv)
if [ -z "$STORAGE" ] || [ "$STORAGE" = None ]; then
  STORAGE=resultsportal$(openssl rand -hex 5)
  az storage account create -g "$RG" -n "$STORAGE" -l "$LOCATION" --sku Standard_LRS \
    --allow-blob-public-access false --min-tls-version TLS1_2 --output none
fi
KEY=$(az storage account keys list -g "$RG" -n "$STORAGE" --query '[0].value' -o tsv)
blob() { az storage blob "$1" --account-name "$STORAGE" --account-key "$KEY" -c portal "${@:2}"; }
az storage container create -n portal --account-name "$STORAGE" --account-key "$KEY" --output none

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# Cloud Shell forgets its files, so the generated secrets are kept in the private container.
# Running this script again then reuses the same values.
if [ "$(blob exists -n secrets.env --query exists -o tsv)" = true ]; then
  blob download -n secrets.env -f "$TMP/secrets.env" --output none
else
  printf 'SECRET_KEY=%s\nSTAFF_PASSWORD=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 6)" > "$TMP/secrets.env"
  blob upload -n secrets.env -f "$TMP/secrets.env" --output none
fi
. "$TMP/secrets.env"
STATE_URL=$(blob generate-sas -n state.json --permissions rcw \
  --expiry "${SAS_EXPIRY:-2027-03-31T00:00Z}" --https-only --full-uri -o tsv)

# The load balancer keeps asking for its current path, so the servers must answer it.
PROBE_PATH=$(az network lb list -g "$RG" --query '[0].probes[0].requestPath' -o tsv)
case "$PROBE_PATH" in ""|None) PROBE_PATH=/health ;; esac
[ "$PROBE_PATH" = / ] && PROBE_TARGET=/ || PROBE_TARGET=/health

sed -e "s|@SECRET_KEY@|$SECRET_KEY|" -e "s|@STAFF_PASSWORD@|$STAFF_PASSWORD|" \
    -e "s|@STATE_URL@|${STATE_URL//&/\\&}|" -e "s|@PROBE_PATH@|$PROBE_PATH|g" \
    -e "s|@PROBE_TARGET@|$PROBE_TARGET|" -e "s|@IMAGE@|$IMAGE|" azure/server-setup.sh > "$TMP/boot.sh"

echo "Setting up the running servers, one at a time. This takes several minutes."
AZURE_RG=$RG AZURE_VMSS=$VMSS bash scripts/on-servers.sh "@$TMP/boot.sh" "PORTAL READY"

echo "Teaching new servers to set themselves up the same way"
az vmss update -g "$RG" -n "$VMSS" --custom-data "$TMP/boot.sh" --output none

echo
echo "Done. Exams office password (save it privately): $STAFF_PASSWORD"
