# account_id and access_emails are not in terraform.tfvars because this repo is
# public. CI passes them as TF_VAR_account_id (repo variable) and
# TF_VAR_access_emails (repo secret); locally, export the same (README.md).

variable "account_id" {
  type        = string
  description = "Cloudflare account ID (the one WifiHaven uses). Any zone's overview sidebar shows it."
  # Redacted in plan output: a repo variable is not masked in the public logs.
  sensitive = true
}

variable "zone_name" {
  type        = string
  description = "Zone that holds var.hostname, e.g. example.com. Must already be active on the account."
}

variable "hostname" {
  type        = string
  description = "Public hostname for kdef, inside var.zone_name."

  validation {
    condition     = var.hostname == var.zone_name || endswith(var.hostname, ".${var.zone_name}")
    error_message = "hostname must be var.zone_name or a name inside it."
  }
}

variable "origin_port" {
  type        = number
  description = "Port the kdef app listens on, on the host where cloudflared runs (docs/deploy-plex.md: 8088)."
}

variable "access_emails" {
  type        = list(string)
  description = "The only identities Cloudflare Access lets through to var.hostname. JSON list in TF_VAR_access_emails."
  # Redacted in plan output, which CI publishes on a public repo.
  sensitive = true

  validation {
    condition     = length(var.access_emails) > 0
    error_message = "access_emails must not be empty: an empty allow-list would lock everyone out."
  }
}

# Google OAuth client for Access login (identity.tf). CI passes them as
# TF_VAR_google_client_id / TF_VAR_google_client_secret from repo secrets.

variable "google_client_id" {
  type        = string
  description = "OAuth client ID of the Google Cloud web client used for Access login."
  sensitive   = true
}

variable "google_client_secret" {
  type        = string
  description = "OAuth client secret of that client."
  sensitive   = true
}
