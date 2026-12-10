# Cloudflare front door for kdef on the home (Plex) server.
#
# Manages (tunnel.tf, access.tf):
#   - A dedicated, remotely managed Cloudflare Tunnel `kdef-home`. It is NOT the
#     WifiHaven tunnel (`wifihaven-home`, managed in the wifihaven repo), which
#     runs on the same host and must stay untouched.
#   - Its ingress: var.hostname -> http://localhost:var.origin_port.
#   - The proxied CNAME var.hostname -> <tunnel-id>.cfargotunnel.com.
#   - A Cloudflare Access app on var.hostname that admits only var.access_emails.
#
# Does NOT manage: the zone itself, the account's login methods (Google and
# One-time PIN, set up by hand in Zero Trust and shared by every Access app), Zero Trust onboarding (team name + plan,
# done once in the dash and shared with WifiHaven), the API tokens, or
# cloudflared on the host (README.md).
#
# State: HCP Terraform (the `cloud {}` block), its own workspace. Organization
# and workspace come from TF_CLOUD_ORGANIZATION / TF_WORKSPACE, auth from
# TF_TOKEN_app_terraform_io. The workspace runs in Local execution mode: HCP
# stores state and the lock, and plan/apply run on the GitHub runner (or your
# machine) with the Cloudflare token from the environment. The state holds
# secrets: the tunnel secret and its connector token.

terraform {
  required_version = ">= 1.9" # variables.tf validation refers to another variable

  cloud {}

  required_providers {
    cloudflare = {
      source = "cloudflare/cloudflare"
      # Same major as the WifiHaven config on this account, whose tunnel and
      # Access resources are known to apply with it.
      version = "~> 4.40"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "cloudflare" {
  # Reads CLOUDFLARE_API_TOKEN from the environment.
}

data "cloudflare_zone" "this" {
  account_id = var.account_id
  name       = var.zone_name
}
