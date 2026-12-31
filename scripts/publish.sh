#!/usr/bin/env bash
# Builds the first image and pushes it to Docker Hub, before any pipeline exists.
# Run in the Codespace after "docker login". Usage: bash scripts/publish.sh
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=${DH:-hamzaasif684}/results-portal
TAG=manual-1-$(git rev-parse --short=7 HEAD)
docker build --platform linux/amd64 --build-arg "APP_VERSION=$TAG" -t "$REPO:$TAG" -t "$REPO:live" .
docker push "$REPO:$TAG"
docker push "$REPO:live"
echo "Published $REPO:$TAG"
