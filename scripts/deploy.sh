#!/usr/bin/env bash
# Deploys a published image to the Azure virtual machine and checks the public site.
# Usage: scripts/deploy.sh <dockerhub-user>/results-portal:<tag>   (az must be signed in)
set -euo pipefail
export MSYS_NO_PATHCONV=1
RG=${AZURE_RG:-rg-results-portal}
VM=${AZURE_VM:-portal-vm}

IMAGE=$1
[[ $IMAGE =~ ^[a-z0-9]+/results-portal:[a-z]+-[0-9]+-[0-9a-f]{7}$ ]] || { echo "Unexpected image: $IMAGE" >&2; exit 1; }
VERSION=${IMAGE##*:}
URL=$(az vm show -g "$RG" -n "$VM" --query tags.url -o tsv | tr -d '\r')

# Azure runs one command at a time on a machine, so wait if the other pipeline is busy.
for TRY in 1 2 3 4 5 6 7 8; do
  if OUT=$(az vm run-command invoke -g "$RG" -n "$VM" --command-id RunShellScript \
      --scripts "/opt/portal/deploy docker.io/$IMAGE" --query 'value[0].message' -o tsv 2>&1); then break; fi
  echo "Attempt $TRY: ${OUT##*$'\n'}"
  [ "$TRY" -lt 8 ] || exit 1
  sleep "${DELAY:-30}"
done
echo "$OUT" | tail -n 25
# Azure reports success even when the script inside failed, so look for its last line.
[[ $OUT == *"PORTAL READY: $VERSION "* ]] || { echo "Stopped: the new version was not deployed" >&2; exit 1; }

echo "$URL" > portal-url.txt
[ -z "${GITHUB_OUTPUT:-}" ] || echo "url=$URL" >> "$GITHUB_OUTPUT"
for _ in $(seq 1 10); do
  BODY=$(curl -sS --max-time 10 "$URL/health" 2>&1 || true)
  if [[ $BODY == *"\"$VERSION\""* ]]; then echo "Live on Azure: $VERSION at $URL"; exit 0; fi
  echo "Waiting: $BODY"; sleep 3
done
# The machine confirmed this version, so a different healthy one means a later release.
if [[ $BODY == *'"status":"ok"'* ]]; then echo "$VERSION was deployed, then the other pipeline released: $BODY"; exit 0; fi
echo "The public site is not answering at $URL" >&2
exit 1
