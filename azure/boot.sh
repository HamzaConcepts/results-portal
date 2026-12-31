#!/bin/bash
# Runs once, when the virtual machine first starts. setup.sh fills in the @VALUES@.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive HOME=/root
APT="apt-get -o DPkg::Lock::Timeout=300"
$APT update -q
$APT install -y -q docker.io
systemctl enable --now docker

mkdir -p /opt/portal/scripts /opt/portal/practice
(umask 077; printf 'SECRET_KEY=%s\nSTAFF_PASSWORD=%s\n' '@SECRET_KEY@' '@STAFF_PASSWORD@' > /opt/portal/portal.env)
echo '@NGINX@' | base64 -d > /opt/portal/practice/nginx.conf
echo '@DEPLOY@' | base64 -d > /opt/portal/scripts/deploy-servers.sh
cat > /opt/portal/deploy <<'DEPLOY'
#!/bin/bash
export HOME=/root PORT=80 WHERE="Azure virtual machine" ENV_FILE=/opt/portal/portal.env
bash /opt/portal/scripts/deploy-servers.sh "$1" 2>&1
STATUS=$?
docker image prune -af --filter until=24h > /dev/null
exit $STATUS
DEPLOY
chmod 755 /opt/portal/deploy
/opt/portal/deploy "@IMAGE@"
