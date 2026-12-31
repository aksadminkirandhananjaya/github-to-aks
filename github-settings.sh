#!/usr/bin/env bash
# Copies the Terraform outputs into the GitHub repo settings
set -euo pipefail
out() { terraform -chdir=infra output -raw "$1"; }

gh secret set AZURE_CLIENT_ID       --body "$(out client_id)"
gh secret set AZURE_TENANT_ID       --body "$(out tenant_id)"
gh secret set AZURE_SUBSCRIPTION_ID --body "$(out subscription_id)"

gh variable set ACR_NAME            --body "$(out acr_name)"
gh variable set ACR_LOGIN_SERVER    --body "$(out acr_login_server)"
gh variable set RESOURCE_GROUP      --body "$(out resource_group)"
gh variable set CLUSTER_NAME        --body "$(out cluster_name)"