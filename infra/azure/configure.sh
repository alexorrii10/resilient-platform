#!/usr/bin/env bash
# Copies Terraform's outputs into the GitOps overlay. Review the diff and commit it.
set -euo pipefail
cd "$(dirname "$0")"
db=../../gitops/platform/database/azure
ACCOUNT=$(terraform output -raw backup_account) CLIENT=$(terraform output -raw database_client_id)
export ACCOUNT CLIENT
perl -pi -e 's/BACKUP_ACCOUNT/$ENV{ACCOUNT}/' "$db/object-store.yaml"
perl -pi -e 's/DATABASE_CLIENT_ID/$ENV{CLIENT}/' "$db/kustomization.yaml"
git diff --stat -- "$db"
