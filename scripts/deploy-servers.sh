#!/usr/bin/env bash
# Runs two portal servers and a load balancer in this machine's Docker, and updates them
# one at a time so the site stays up. A new version that fails its check is never used.
# Used on the Azure virtual machine, and by deploy-practice.sh.
# Usage: scripts/deploy-servers.sh <image>
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE=$1
VERSION=${IMAGE##*:}
NET=portal-practice
LB=portal-lb
PORT=${PORT:-8000}
WHERE=${WHERE:-Practice deployment (not Azure)}
ENV_FILE=${ENV_FILE:-practice/portal.env}   # SECRET_KEY and STAFF_PASSWORD
lb_get() { docker exec "$LB" wget -qO- -T 5 "http://127.0.0.1$1"; }

docker image inspect "$IMAGE" > /dev/null 2>&1 || docker pull -q "$IMAGE"
docker network inspect "$NET" > /dev/null 2>&1 || docker network create --subnet 172.30.0.0/24 "$NET" > /dev/null

start() {   # name, then extra docker options
  docker run -d --name "$1" --network "$NET" --restart unless-stopped \
    --env-file "$ENV_FILE" \
    -e SERVER_LABEL="$1" -v portal-practice-data:/data "${@:2}" "$IMAGE" > /dev/null
}

# Test the new version beside the running ones before touching them.
docker rm -f portal-check > /dev/null 2>&1 || true
start portal-check
HEALTHY=no
for _ in $(seq 1 20); do
  sleep 1
  if docker exec portal-check python -c \
     'import urllib.request as u; u.urlopen("http://127.0.0.1:8000/", timeout=3)' 2> /dev/null; then HEALTHY=yes; break; fi
done
[ "$HEALTHY" = yes ] || docker logs --tail 15 portal-check 2>&1
docker rm -f portal-check > /dev/null
[ "$HEALTHY" = yes ] || { echo "PORTAL FAILED: kept the old version" >&2; exit 1; }

for N in 1 2; do
  echo "--- portal-server-$N"
  docker rm -f "portal-server-$N" > /dev/null 2>&1 || true
  start "portal-server-$N" --ip "172.30.0.1$N"
  sleep 4   # let this one start before the next is replaced
done

if ! docker inspect "$LB" > /dev/null 2>&1; then
  docker create --name "$LB" --network "$NET" --restart unless-stopped -p "$PORT:80" nginx:stable-alpine > /dev/null
  docker cp practice/nginx.conf "$LB:/etc/nginx/conf.d/default.conf"
fi
docker start "$LB" > /dev/null

MATCHES=0
for _ in $(seq 1 40); do
  BODY=$(lb_get /health 2>&1 || true)
  if [[ $BODY == *"\"$VERSION\""* ]]; then MATCHES=$((MATCHES + 1)); else MATCHES=0; echo "Waiting: $BODY"; sleep 1; fi
  if [ "$MATCHES" -eq 10 ]; then
    [[ $(lb_get /) == *"Results Portal"* ]]
    echo "PORTAL READY: $VERSION on port $PORT. $WHERE"
    exit 0
  fi
done
echo "$VERSION did not become healthy" >&2
exit 1
