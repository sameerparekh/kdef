output "url" {
  description = "Public URL of kdef, behind Cloudflare Access."
  value       = "https://${var.hostname}"
}

output "tunnel_id" {
  description = "ID of the kdef-home Cloudflare Tunnel."
  value       = cloudflare_zero_trust_tunnel_cloudflared.kdef.id
}

output "tunnel_token" {
  description = "Connector token for cloudflared on the host (README.md). Secret: never commit it."
  value       = cloudflare_zero_trust_tunnel_cloudflared.kdef.tunnel_token
  sensitive   = true
}
