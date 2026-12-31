#!/usr/bin/env bash
# Usage: scripts/deploy.sh <dockerhub-user>/results-portal:<tag>
# Updates the servers one at a time, checks the public site, then marks the image as live.
# Needs: az signed in, docker logged in, AZURE_RG, AZURE_VMSS and PORTAL_URL.
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1

IMAGE=$1
: "${AZURE_RG:?}" "${AZURE_VMSS:?}" "${PORTAL_URL:?}"
[[ $IMAGE =~ ^[a-z0-9]+/results-portal:[a-z]+-[0-9]+-[0-9a-f]{7}$ ]] || { echo "Unexpected image: $IMAGE" >&2; exit 1; }
VERSION=${IMAGE##*:}

bash scripts/on-servers.sh "/usr/local/bin/portal-deploy docker.io/$IMAGE" "PORTAL READY"

# The load balancer picks a server each time, so ask until 10 answers in a row match.
# --insecure: the demo uses a self-signed certificate.
MATCHES=0
for _ in $(seq 1 "${ATTEMPTS:-60}"); do
  BODY=$(curl --insecure -sS --max-time 10 "$PORTAL_URL/health" 2>&1 || true)
  if [[ $BODY == *"\"$VERSION\""* ]]; then MATCHES=$((MATCHES + 1)); else MATCHES=0; echo "Waiting: $BODY"; sleep 2; fi
  if [ "$MATCHES" -eq 10 ]; then
    docker buildx imagetools create -t "${IMAGE%:*}:live" "$IMAGE"
    echo "Live on every server: $VERSION at $PORTAL_URL"
    exit 0
  fi
done
echo "$VERSION did not become healthy" >&2
exit 1
