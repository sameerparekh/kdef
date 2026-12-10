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
# the connector on the host (cloudflared/compose.yml, README.md).
#
# State: Cloudflare R2 through the S3 backend (README.md). The bucket is made by
# hand (it has to exist before the first init). The endpoint holds the account
# ID, so it comes from AWS_ENDPOINT_URL_S3 rather than this file, and the R2
# key pair from AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY. Locking uses a lock
# object next to the state (use_lockfile), which relies on R2's conditional
# writes. The state holds secrets: the tunnel secret and its connector token.

terraform {
  # 1.9: variables.tf validation refers to another variable. 1.10: use_lockfile.
  required_version = ">= 1.10"

  backend "s3" {
    bucket = "kdef-terraform-state"
    key    = "infra/cloudflare/terraform.tfstate"
    region = "auto"

    use_lockfile                = true
    use_path_style              = true
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_s3_checksum            = true
  }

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
