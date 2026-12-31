#!/bin/bash
# Turns an Ubuntu server into a portal host. setup.sh fills in the @VALUES@.
# Runs on today's servers once, and at first boot on every server autoscale adds.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
APT="apt-get -o DPkg::Lock::Timeout=300"
$APT update -q
$APT install -y -q docker.io nginx openssl

umask 077
cat > /etc/portal.env <<'ENV'
SECRET_KEY=@SECRET_KEY@
STAFF_PASSWORD=@STAFF_PASSWORD@
STATE_URL=@STATE_URL@
COOKIE_SECURE=1
ENV
umask 022

if [ ! -f /etc/nginx/portal.key ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -days 90 -subj "/CN=results-portal" \
    -keyout /etc/nginx/portal.key -out /etc/nginx/portal.crt 2>/dev/null
fi

cat > /etc/nginx/portal-routes.conf <<'NGINX'
proxy_set_header Host $host;
location = @PROBE_PATH@ { proxy_pass http://portal@PROBE_TARGET@; }
location = /health { proxy_pass http://portal; }
# Closing the connection lets the load balancer pick a server for every request.
location = /server { proxy_pass http://portal; keepalive_timeout 0; }
NGINX
[ "@PROBE_PATH@" = /health ] && sed -i '/^location = \/health { proxy_pass http:\/\/portal; }$/d' /etc/nginx/portal-routes.conf

cat > /etc/nginx/portal-site.conf <<'NGINX'
server {
    listen 80 default_server;
    include /etc/nginx/portal-routes.conf;
    location / { return 301 https://$host$request_uri; }
}
server {
    listen 443 ssl default_server;
    ssl_certificate /etc/nginx/portal.crt;
    ssl_certificate_key /etc/nginx/portal.key;
    client_max_body_size 1m;
    include /etc/nginx/portal-routes.conf;
    location / { proxy_pass http://portal; }
}
NGINX

cat > /usr/local/bin/portal-deploy <<'DEPLOY'
#!/bin/bash
# portal-deploy IMAGE: start the new version beside the old one, test it, then switch.
set -euo pipefail
image=$1
site=/etc/nginx/sites-enabled/portal
old=$(cat /etc/portal-port 2>/dev/null || echo 8002)
new=$([ "$old" = 8001 ] && echo 8002 || echo 8001)

docker pull -q "$image"
docker rm -f "portal-$new" >/dev/null 2>&1 || true
docker run -d --name "portal-$new" --restart unless-stopped --env-file /etc/portal.env \
  -e SERVER_LABEL="$(hostname)" -p "127.0.0.1:$new:8000" "$image" >/dev/null

healthy=no
for _ in $(seq 1 20); do
  sleep 2
  if curl -fsS -o /dev/null "http://127.0.0.1:$new/" 2>/dev/null; then healthy=yes; break; fi
done
if [ $healthy = no ]; then
  docker logs --tail 15 "portal-$new" 2>&1
  docker rm -f "portal-$new" >/dev/null
  echo "PORTAL FAILED: kept the old version"
  exit 1
fi

{ echo "upstream portal { server 127.0.0.1:$new; }"; cat /etc/nginx/portal-site.conf; } > "$site.new"
mv "$site.new" "$site"
find /etc/nginx/sites-enabled /etc/nginx/conf.d -mindepth 1 ! -name portal -delete   # earlier sites
nginx -t -q
systemctl reload-or-restart nginx
echo "$new" > /etc/portal-port
sleep 5
docker rm -f "portal-$old" >/dev/null 2>&1 || true
docker image prune -af >/dev/null
echo "PORTAL READY $image"
DEPLOY
chmod +x /usr/local/bin/portal-deploy

portal-deploy "@IMAGE@"
