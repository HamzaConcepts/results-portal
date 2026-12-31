#!/usr/bin/env bash
# One-time setup. Run it in Azure Cloud Shell (Bash), which is already signed in.
# Gives each pipeline its own Azure identity, limited to this project's resource group.
# Usage: bash azure/connect-pipelines.sh <github-owner>/<repository>
set -euo pipefail
export MSYS_NO_PATHCONV=1
RG=${AZURE_RG:-rg-results-portal-live}
SLUG=${1:?Give the repository as owner/name}
SUB=$(az account show --query id -o tsv | tr -d '\r')
TENANT=$(az account show --query tenantId -o tsv | tr -d '\r')
SCOPE=/subscriptions/$SUB/resourceGroups/$RG
ROLE="Virtual Machine Contributor"

echo "GitHub Actions: an identity that trusts only this repository's production environment"
az provider register --namespace Microsoft.ManagedIdentity --wait
az identity create -g "$RG" -n results-portal-github --output none
CLIENT_ID=$(az identity show -g "$RG" -n results-portal-github --query clientId -o tsv | tr -d '\r')
PRINCIPAL_ID=$(az identity show -g "$RG" -n results-portal-github --query principalId -o tsv | tr -d '\r')
az role assignment create --role "$ROLE" --assignee-object-id "$PRINCIPAL_ID" \
  --assignee-principal-type ServicePrincipal --scope "$SCOPE" --output none
# Repositories created after 15 July 2026 include numeric IDs in the OIDC subject.
SUBJECT=$(curl -fsS "https://api.github.com/repos/$SLUG" | python3 -c '
import json, sys
r = json.load(sys.stdin)
print("repo:%s@%s/%s@%s:environment:production" % (r["owner"]["login"], r["owner"]["id"], r["name"], r["id"]))')
az identity federated-credential create -g "$RG" --identity-name results-portal-github \
  --name production --issuer https://token.actions.githubusercontent.com \
  --audiences api://AzureADTokenExchange --subject "$SUBJECT" --output none

cat <<TEXT

Add these in GitHub under Settings > Secrets and variables > Actions > Variables:
  AZURE_CLIENT_ID        $CLIENT_ID
  AZURE_TENANT_ID        $TENANT
  AZURE_SUBSCRIPTION_ID  $SUB
  DOCKERHUB_USERNAME     ${DH:-hamzaasif684}
and this one under Secrets:
  DOCKERHUB_TOKEN        your github-actions Docker Hub token

TEXT

echo "Jenkins: a service principal. Its password is shown once, so copy it straight into Jenkins."
if ! az ad sp create-for-rbac --name results-portal-jenkins --role "$ROLE" --scopes "$SCOPE" \
     --query '{"azure-sp username":appId, "azure-sp password":password, "azure-tenant":tenant}' -o yaml; then
  echo "This Azure account may not create app sign-ins. GitHub Actions is ready; Jenkins needs another sign-in." >&2
  exit 1
fi
