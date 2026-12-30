#!/usr/bin/env bash
# Lab: two Standard_D4s_v6 nodes in East US = 2 x $0.202 = about $0.40 an hour,
# plus the registry, load balancer, public IPs and disks. Delete it the same day.
# Needs: Azure CLI, Terraform, kubectl, kubelogin, GitHub CLI, git,
# and an Azure role that can create resources AND assign roles (e.g. Owner).
# Run this from the root of your github-to-aks folder.
set -euo pipefail

# 1. Sign in
az account show >/dev/null 2>&1 || az login
gh auth status >/dev/null 2>&1 || gh auth login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# 2. Names
LOC=eastus
STATE_RG=rg-tfstate-demo-eus
SUFFIX=$(echo -n "$ARM_SUBSCRIPTION_ID" | cksum | cut -c1-6)
STATE_SA=sttforchard$SUFFIX
ACR_NAME=acrorchard$SUFFIX

# 3. Turn on the Azure services this lab uses
for P in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.ManagedIdentity Microsoft.Storage Microsoft.Network Microsoft.Compute; do
  az provider register --namespace "$P" --wait
done

# 4. Storage for the Terraform state
az group create --name $STATE_RG --location $LOC --tags env=demo owner=vcloudbitsbytes -o none
az storage account create --name $STATE_SA --resource-group $STATE_RG --location $LOC \
  --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false -o none
ME=$(az ad signed-in-user show --query id -o tsv)
SA_ID=$(az storage account show --name $STATE_SA --resource-group $STATE_RG --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none
az storage container-rm create --name tfstate --storage-account $STATE_SA --resource-group $STATE_RG -o none

# 5. An empty GitHub repo (nothing is pushed yet)
git init -q -b main 2>/dev/null || true
gh repo view github-to-aks >/dev/null 2>&1 || gh repo create github-to-aks --private
git remote get-url origin >/dev/null 2>&1 || \
  git remote add origin "$(gh repo view github-to-aks --json url -q .url).git"

# 6. The subject GitHub will send, in the new format with IDs
OWNER=$(gh api user --jq .login)
SUBJECT=$(gh api "repos/$OWNER/github-to-aks" \
  --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id):ref:refs/heads/main"')

# 7. Hand the values to Terraform
cat > infra/backend.hcl <<EOF
resource_group_name  = "$STATE_RG"
storage_account_name = "$STATE_SA"
container_name       = "tfstate"
key                  = "orchard-demo.tfstate"
use_azuread_auth     = true
EOF
cat > infra/terraform.tfvars <<EOF
acr_name       = "$ACR_NAME"
github_subject = "$SUBJECT"
EOF

echo "Done. Subject is: $SUBJECT"