# Dedicated tunnel for kdef. Remotely managed (config_src = "cloudflare"): the
# ingress below lives in Cloudflare, so the host only needs the connector token,
# never a config.yml. Changing a route is a PR to this file.

resource "random_bytes" "tunnel_secret" {
  length = 32
}

resource "cloudflare_zero_trust_tunnel_cloudflared" "kdef" {
  account_id = var.account_id
  name       = "kdef-home"
  secret     = random_bytes.tunnel_secret.base64
  config_src = "cloudflare"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "kdef" {
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.kdef.id

  config {
    # cloudflared runs with host networking (cloudflared/compose.yml), so the app is on localhost.
    ingress_rule {
      hostname = var.hostname
      service  = "http://localhost:${var.origin_port}"
    }

    # Required catch-all.
    ingress_rule {
      service = "http_status:404"
    }
  }
}

# Proxied (orange cloud): <tunnel-id>.cfargotunnel.com only answers through
# Cloudflare's edge, which is also where Access is enforced.
resource "cloudflare_record" "kdef" {
  zone_id = data.cloudflare_zone.this.id
  name    = var.hostname
  type    = "CNAME"
  content = cloudflare_zero_trust_tunnel_cloudflared.kdef.cname
  proxied = true
  ttl     = 1
  comment = "Cloudflare Tunnel kdef-home (sameerparekh/kdef infra/cloudflare)"
}
