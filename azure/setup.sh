#!/usr/bin/env bash
# One-time setup, run by a person who is signed in with "az login".
# Usage: DH=<dockerhub-user> bash azure/setup.sh [tag already on Docker Hub]
# Without a tag it builds and pushes the current commit first ("docker login" needed).
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1   # stops Git Bash on Windows rewriting /paths

RG=${AZURE_RG:-rg-results-portal-live}
VMSS=${AZURE_VMSS:-portal-vmss}
REPO=${DH:?Set DH to your Docker Hub username}/results-portal
TAG=${1:-}
if [ -z "$TAG" ]; then
  TAG=manual-1-$(git rev-parse --short=7 HEAD)
  docker build --platform linux/amd64 --build-arg "APP_VERSION=$TAG" -t "$REPO:$TAG" .
  docker push "$REPO:$TAG"
fi

# Kept locally and out of Git, so running this again reuses the same values.
if [ ! -f portal-secrets.env ]; then
  (umask 077; printf 'SECRET_KEY=%s\nSTAFF_PASSWORD=%s\nSTORAGE=%s\n' \
    "$(openssl rand -hex 32)" "$(openssl rand -hex 6)" "portal$(openssl rand -hex 6)" > portal-secrets.env)
fi
. ./portal-secrets.env

az account show --query '{subscription:name}' -o table
az provider register --namespace Microsoft.Storage --wait
echo "Storage for marks and the release setting"
LOCATION=$(az group show -n "$RG" --query location -o tsv | tr -d '\r')
az storage account create -g "$RG" -n "$STORAGE" -l "$LOCATION" --sku Standard_LRS \
  --allow-blob-public-access false --min-tls-version TLS1_2 --output none
KEY=$(az storage account keys list -g "$RG" -n "$STORAGE" --query '[0].value' -o tsv | tr -d '\r')
az storage container create -n portal --account-name "$STORAGE" --account-key "$KEY" --output none
STATE_URL=$(az storage blob generate-sas --account-name "$STORAGE" --account-key "$KEY" \
  -c portal -n state.json --permissions rcw --expiry "${SAS_EXPIRY:-2027-03-31T00:00Z}" \
  --https-only --full-uri -o tsv | tr -d '\r')

# The load balancer keeps asking for its current path, so the servers must answer it.
PROBE_PATH=$(az network lb list -g "$RG" --query '[0].probes[0].requestPath' -o tsv | tr -d '\r')
case "$PROBE_PATH" in ""|None) PROBE_PATH=/health ;; esac
[ "$PROBE_PATH" = / ] && PROBE_TARGET=/ || PROBE_TARGET=/health

render() {   # the image to start with
  sed -e "s|@SECRET_KEY@|$SECRET_KEY|" -e "s|@STAFF_PASSWORD@|$STAFF_PASSWORD|" \
      -e "s|@STATE_URL@|${STATE_URL//&/\\&}|" -e "s|@PROBE_PATH@|$PROBE_PATH|g" \
      -e "s|@PROBE_TARGET@|$PROBE_TARGET|" -e "s|@IMAGE@|$1|" azure/server-setup.sh
}
BOOT=.portal-boot.sh NOW=.portal-now.sh
trap 'rm -f "$BOOT" "$NOW"' EXIT
render "docker.io/$REPO:live" > "$BOOT"
render "docker.io/$REPO:$TAG" > "$NOW"

echo "Setting up the running servers, one at a time"
AZURE_RG=$RG AZURE_VMSS=$VMSS bash scripts/on-servers.sh "@$NOW" "PORTAL READY"

echo "Marking $TAG as the live version for new servers"
docker buildx imagetools create -t "$REPO:live" "$REPO:$TAG"
az vmss update -g "$RG" -n "$VMSS" --custom-data "$BOOT" --output none

echo "Done. The exams office password is in portal-secrets.env"
