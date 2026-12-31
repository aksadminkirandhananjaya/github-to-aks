#!/usr/bin/env bash
set -euo pipefail
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
terraform -chdir=infra destroy
az group delete --name rg-tfstate-demo-eus --yes --no-wait