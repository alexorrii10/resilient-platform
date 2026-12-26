#!/usr/bin/env bash
# Creates, once, the storage for Terraform's state. It lives outside Terraform and outside the
# project's resource group, so that `terraform destroy` does not delete its own state.
set -euo pipefail
cd "$(dirname "$0")"
rg=rg-resilient-tfstate loc=${LOCATION:-spaincentral}
sub=$(az account show --query id -o tsv)
echo "Subscription: $(az account show --query name -o tsv)"
read -r -p "Create the state storage in $loc? [y/N] " ok; [ "$ok" = y ]
account=sttf$(printf %s "$sub" | shasum -a 256 | cut -c1-12)
az group create -n "$rg" -l "$loc" -o none
az storage account create -n "$account" -g "$rg" -l "$loc" --sku Standard_LRS --allow-shared-key-access false --allow-blob-public-access false --min-tls-version TLS1_2 -o none
az storage account blob-service-properties update --account-name "$account" -g "$rg" --enable-versioning true -o none
az role assignment create --assignee "$(az ad signed-in-user show --query id -o tsv)" --role "Storage Blob Data Contributor" --scope "/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.Storage/storageAccounts/$account" -o none
az storage container create --account-name "$account" -n tfstate --auth-mode login -o none
printf 'resource_group_name  = "%s"\nstorage_account_name = "%s"\n' "$rg" "$account" >backend.hcl
echo "Done. Now: terraform init -backend-config=backend.hcl"
