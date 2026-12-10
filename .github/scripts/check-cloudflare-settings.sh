#!/usr/bin/env bash
# Fails the Cloudflare Terraform workflow if a repo secret or variable it needs
# is unset, listing every missing one at once (docs/process/no-dark-by-default.md).
# The names are documented in infra/cloudflare/README.md.
set -euo pipefail

missing=()
[[ -n "${TF_TOKEN_app_terraform_io:-}" ]] || missing+=("secret TF_API_TOKEN")
[[ -n "${CLOUDFLARE_API_TOKEN:-}" ]] || missing+=("secret CLOUDFLARE_API_TOKEN")
[[ -n "${TF_VAR_access_emails:-}" ]] || missing+=("secret TF_VAR_ACCESS_EMAILS")
[[ -n "${TF_VAR_google_client_id:-}" ]] || missing+=("secret GOOGLE_OAUTH_CLIENT_ID")
[[ -n "${TF_VAR_google_client_secret:-}" ]] || missing+=("secret GOOGLE_OAUTH_CLIENT_SECRET")
[[ -n "${TF_VAR_account_id:-}" ]] || missing+=("variable CLOUDFLARE_ACCOUNT_ID")
[[ -n "${TF_CLOUD_ORGANIZATION:-}" ]] || missing+=("variable TF_CLOUD_ORGANIZATION")

if ((${#missing[@]} > 0)); then
  echo "::error::Missing repo settings for infra/cloudflare (see infra/cloudflare/README.md):" >&2
  printf '  - %s\n' "${missing[@]}" >&2
  exit 1
fi
echo "Cloudflare Terraform settings present."
