# Google login for Access. Identity providers are account-wide in Zero Trust,
# so this one is also offered on WifiHaven's Access apps that don't restrict
# allowed_idps; who gets in is still decided by each app's policy.
#
# The kdef app (access.tf) leaves allowed_idps unset, so its login page offers
# every enabled method: Google, plus One-time PIN as the fallback (enabled in
# the dash, Zero Trust -> Settings -> Authentication, and not managed here).
#
# The OAuth client is created by hand in Google Cloud (README.md) with redirect
# URI https://<team>.cloudflareaccess.com/cdn-cgi/access/callback.

resource "cloudflare_zero_trust_access_identity_provider" "google" {
  account_id = var.account_id
  name       = "Google"
  type       = "google"

  config {
    client_id     = var.google_client_id
    client_secret = var.google_client_secret
  }
}
