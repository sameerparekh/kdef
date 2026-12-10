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

# A plain string rather than list(string): Terraform parses a list from the
# environment as HCL, so a secret typed as `a@x.com,b@y.com` failed init with
# "Invalid character". local.access_emails accepts commas, whitespace or
# newlines between addresses, and a JSON list too.
variable "access_emails" {
  type        = string
  description = "The only identities Cloudflare Access lets through to var.hostname, separated by commas, spaces or newlines."
  # Redacted in plan output, which CI publishes on a public repo.
  sensitive = true

  validation {
    condition = (
      length(regexall("[^\\s,\\[\\]\"']+", var.access_emails)) > 0 &&
      alltrue([for e in regexall("[^\\s,\\[\\]\"']+", var.access_emails) : can(regex("^[^@]+@[^@]+\\.[^@]+$", e))])
    )
    error_message = "access_emails must hold at least one address, and every entry must look like an email address. An empty allow-list would lock everyone out."
  }
}

locals {
  # Every address in var.access_emails; separators, JSON brackets and quotes dropped.
  access_emails = regexall("[^\\s,\\[\\]\"']+", var.access_emails)
}

