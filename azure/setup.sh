#!/usr/bin/env bash
# One-time setup for an empty subscription. Run it in Azure Cloud Shell (Bash):
#   bash azure/setup.sh
# Creates one small Linux virtual machine that runs the portal, and gives each pipeline its
# own Azure sign-in. Running it again is safe. Delete everything with:
#   az group delete -n rg-results-portal --yes
set -euo pipefail
cd "$(dirname "$0")/.."
export MSYS_NO_PATHCONV=1
umask 077
RG=rg-results-portal
VM=portal-vm
DH=${DH:-hamzaasif684}
SLUG=${SLUG:-HamzaConcepts/results-portal}
REGIONS=${REGIONS:-centralindia uaenorth southeastasia koreacentral northeurope swedencentral uksouth eastus2 centralus westus2 westus3 canadacentral}
SIZES=${SIZES:-Standard_B2s Standard_B2als_v2 Standard_B2s_v2 Standard_B2as_v2 Standard_B1ms Standard_D2s_v3 Standard_D2as_v5 Standard_D2s_v5}
az() { command az "$@" --only-show-errors; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

read -r STATE SUB TENANT NAME < <(az account show --query '[state,id,tenantId,name]' -o tsv | tr -d '\r' | tr '\n' ' '; echo)
echo "Subscription: $NAME ($STATE)"
[ "$STATE" = Enabled ] || { echo "This subscription is not active. Switch to the new account first." >&2; exit 1; }

echo "1/4 Switching on the Azure services this needs (up to a few minutes)"
for P in Microsoft.Compute Microsoft.Network Microsoft.ManagedIdentity; do az provider register --namespace $P --wait; done

fresh_group() { az group create -n $RG -l "${1:-centralindia}" --tags project=results-portal --output none; }

# Sizes this subscription may use in a region and has spare quota for, in the order of $SIZES.
usable_sizes() {
  command az vm list-skus -l "$1" --resource-type virtualMachines --size Standard_ --only-show-errors \
    --query '[].{name:name,family:family,restrictions:restrictions,capabilities:capabilities}' -o json > "$TMP/skus" 2> /dev/null || return 0
  command az vm list-usage -l "$1" --only-show-errors -o json > "$TMP/usage" 2> /dev/null || return 0
  # shellcheck disable=SC2086
  python3 - "$TMP/skus" "$TMP/usage" $SIZES <<'PY'
import json, sys
skus = {s["name"]: s for s in json.load(open(sys.argv[1]))}
free = {u["name"]["value"].lower(): int(u["limit"]) - int(u["currentValue"]) for u in json.load(open(sys.argv[2]))}
for size in sys.argv[3:]:
    sku = skus.get(size)
    if not sku or any(r.get("type") == "Location" for r in sku["restrictions"] or []):
        continue
    cpus = next(int(c["value"]) for c in sku["capabilities"] if c["name"] == "vCPUs")
    if min(free.get("cores", 0), free.get(sku["family"].lower(), 0)) >= cpus:
        print(size)
PY
}

create_vm() {   # region, size
  az vm create -g $RG -n $VM -l "$1" --size "$2" --image Ubuntu2404 \
    --admin-username portaladmin --generate-ssh-keys --nsg-rule NONE \
    --public-ip-sku Standard --public-ip-address-dns-name "$LABEL" \
    --storage-sku StandardSSD_LRS --custom-data "$TMP/boot.sh" \
    --tags project=results-portal "url=http://$LABEL.$1.cloudapp.azure.com" --output none
}

echo "2/4 Virtual machine"
if [ "$(az group exists -n $RG)" != true ]; then fresh_group; fi
if [ -n "$(az vm list -g $RG --query "[?name=='$VM' && provisioningState=='Succeeded'].name" -o tsv)" ]; then
  echo "Already there"
else
  IMAGE=docker.io/$DH/results-portal:$(curl -fsS "https://hub.docker.com/v2/repositories/$DH/results-portal/tags?page_size=50" | python3 -c '
import json, re, sys
print(next(t["name"] for t in json.load(sys.stdin)["results"] if re.fullmatch(r"actions-\d+-[0-9a-f]{7}", t["name"])))')
  LABEL=results-portal-$(printf %s "$SUB" | sha256sum | cut -c1-8)
  sed -e "s|@SECRET_KEY@|$(openssl rand -hex 32)|" -e "s|@STAFF_PASSWORD@|$(openssl rand -hex 4)|" \
      -e "s|@NGINX@|$(base64 -w0 practice/nginx.conf)|" -e "s|@DEPLOY@|$(base64 -w0 scripts/deploy-servers.sh)|" \
      -e "s|@IMAGE@|$IMAGE|" azure/boot.sh > "$TMP/boot.sh"
  DONE=no
  for REGION in $REGIONS; do
    FOUND=$(usable_sizes "$REGION")
    echo "$REGION: ${FOUND:-no usable size}" | tr '\n' ' '; echo
    for SIZE in $FOUND; do
      echo "Creating $SIZE in $REGION (2 to 4 minutes)"
      if create_vm "$REGION" "$SIZE" 2> "$TMP/error"; then DONE=yes; break 2; fi
      grep -oE '"?(message|Message)"?: ?"[^"]{0,220}' "$TMP/error" | tail -1 || tail -n 2 "$TMP/error"
      # Clear a half-made attempt, but only in the group this script made.
      if [ -n "$(az resource list -g $RG --query '[].id' -o tsv)" ] &&
         [ "$(az group show -n $RG --query tags.project -o tsv | tr -d '\r')" = results-portal ]; then
        az group delete -n $RG --yes
        fresh_group
      fi
    done
  done
  [ $DONE = yes ] || { echo "Azure offered no usable machine. Send this whole output to Claude." >&2; exit 1; }
fi
az vm open-port -g $RG -n $VM --port 80 --priority 900 --output none
URL=$(az vm show -g $RG -n $VM --query tags.url -o tsv | tr -d '\r')

echo "3/4 Waiting for the portal at $URL (up to 10 minutes)"
UP=no
for _ in $(seq 1 "${ATTEMPTS:-60}"); do
  if curl -fsS --max-time 8 "$URL/health" 2> /dev/null; then UP=yes; break; fi
  sleep 10
done
on_vm() { az vm run-command invoke -g $RG -n $VM --command-id RunShellScript --scripts "$1" --query 'value[0].message' -o tsv; }
[ $UP = yes ] || { on_vm 'tail -n 30 /var/log/cloud-init-output.log' || true; echo "The portal did not start. Send this output to Claude." >&2; exit 1; }
STAFF_PASSWORD=$(on_vm 'grep STAFF_PASSWORD /opt/portal/portal.env' | grep -oE 'STAFF_PASSWORD=[0-9a-f]+' | cut -d= -f2)

echo "4/4 Sign-ins for the pipelines, limited to this resource group"
SCOPE=/subscriptions/$SUB/resourceGroups/$RG
ROLE="Virtual Machine Contributor"
az identity create -g $RG -n results-portal-github --output none
CLIENT_ID=$(az identity show -g $RG -n results-portal-github --query clientId -o tsv | tr -d '\r')
PRINCIPAL_ID=$(az identity show -g $RG -n results-portal-github --query principalId -o tsv | tr -d '\r')
az role assignment create --role "$ROLE" --assignee-object-id "$PRINCIPAL_ID" \
  --assignee-principal-type ServicePrincipal --scope "$SCOPE" --output none
# GitHub signs in without a password. Azure trusts only this repository's production environment.
# Repositories created after 15 July 2026 include numeric IDs in this name.
SUBJECT=$(curl -fsS "https://api.github.com/repos/$SLUG" | python3 -c '
import json, sys
r = json.load(sys.stdin)
print("repo:%s@%s/%s@%s:environment:production" % (r["owner"]["login"], r["owner"]["id"], r["name"], r["id"]))')
az identity federated-credential create -g $RG --identity-name results-portal-github \
  --name production --issuer https://token.actions.githubusercontent.com \
  --audiences api://AzureADTokenExchange --subject "$SUBJECT" --output none

cat <<TEXT

PUBLIC SITE   $URL

GITHUB: add three variables at https://github.com/$SLUG/settings/variables/actions
  AZURE_CLIENT_ID        $CLIENT_ID
  AZURE_TENANT_ID        $TENANT
  AZURE_SUBSCRIPTION_ID  $SUB

PRIVATE from here down. Do not share or screenshot it.
  Exams office password: $STAFF_PASSWORD
JENKINS: add these as credentials. The password is shown only once.
TEXT
az ad sp create-for-rbac --name results-portal-jenkins --role "$ROLE" --scopes "$SCOPE" \
  --query '{"azure-sp username":appId, "azure-sp password":password, "azure-tenant secret text":tenant}' -o yaml || {
  echo "Jenkins sign-in failed, but the site and GitHub Actions are ready. Tell Claude." >&2; exit 1; }
