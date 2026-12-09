# kdef has no passwords of its own, so Access is the only gate on the public
# hostname. Visitors log in with a one-time PIN sent to their email (or another
# identity provider configured in Zero Trust) and must be on var.access_emails.

resource "cloudflare_zero_trust_access_policy" "kdef_allow" {
  account_id = var.account_id
  name       = "kdef: email allow-list"
  decision   = "allow"

  include {
    email = var.access_emails
  }
}

resource "cloudflare_zero_trust_access_application" "kdef" {
  account_id       = var.account_id
  name             = "kdef"
  domain           = var.hostname
  type             = "self_hosted"
  session_duration = "720h"
  policies         = [cloudflare_zero_trust_access_policy.kdef_allow.id]

  app_launcher_visible = true
}
