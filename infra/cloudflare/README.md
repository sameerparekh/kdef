# Cloudflare: public hostname for kdef behind Access

This Terraform puts kdef, running on the home (Plex) server, on a public hostname without opening any inbound port:

- **Tunnel** `kdef-home` (`tunnel.tf`), dedicated to kdef. It is remotely managed: its ingress (`hostname` → `http://localhost:<origin_port>`, everything else → 404) lives in Cloudflare, so the host only needs the connector token. The WifiHaven tunnel (`wifihaven-home`, in the wifihaven repo) on the same host is not touched by anything here.
- **DNS**: a proxied CNAME `hostname` → `<tunnel-id>.cfargotunnel.com` (`tunnel.tf`).
- **Access** (`access.tf`): a self-hosted Access app on `hostname` with one allow policy for the emails in `access_emails`. kdef itself has no passwords, so this is the only gate. Visitors log in with **Google** (`identity.tf`) or, as a fallback, a **One-time PIN** emailed to them. Both must be on the allow-list either way. Google is managed here; One-time PIN is enabled in the dash (Zero Trust → Settings → Authentication) if it isn't already. Identity providers are account-wide, so the Google login also appears on WifiHaven's Access apps; their own policies still decide who gets in. Sessions last 30 days (`session_duration`).

Not managed here: the zone, Zero Trust onboarding (already done for WifiHaven on the same account), the API tokens, and cloudflared on the host (below).

## Inputs

| variable | where it comes from |
|---|---|
| `zone_name`, `hostname`, `origin_port` | `terraform.tfvars` (committed) |
| `account_id` | repo variable `CLOUDFLARE_ACCOUNT_ID` → `TF_VAR_account_id` |
| `access_emails` | repo secret `TF_VAR_ACCESS_EMAILS` → `TF_VAR_access_emails`, a JSON list such as `["a@example.com","b@example.com"]` |
| `google_client_id`, `google_client_secret` | repo secrets `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET` |

These stay out of the repo because it is public, and all are `sensitive`, so plans print them redacted.

`origin_port` is the port kdef publishes on the host: 8088 on the Plex host (`docs/deploy-plex.md`, `--port`). cloudflared runs on the host, so the origin is `localhost`.

## State: HCP Terraform

The empty `cloud {}` block in `main.tf` takes its settings from the environment:

- `TF_CLOUD_ORGANIZATION`: repo variable of the same name (the WifiHaven org works; this config has its own workspace).
- `TF_WORKSPACE`: `kdef-cloudflare`, set in `.github/workflows/cloudflare.yml`.
- `TF_TOKEN_app_terraform_io`: repo secret `TF_API_TOKEN`.

The workspace must be in **Local** execution mode, so HCP only stores state and the lock and the Cloudflare token never leaves GitHub. The state holds a secret (the tunnel secret and connector token), so keep workspace access to yourself.

## CI

`.github/workflows/cloudflare.yml`, on changes to `infra/cloudflare/**` or the workflow:

- every PR and push: `terraform fmt -check` and `validate` (no secrets needed);
- PRs from this repo: `terraform plan`, also written to the job summary;
- push to `main`: `terraform apply -auto-approve`.

A missing secret or variable fails the run with the full list (`.github/scripts/check-cloudflare-settings.sh`). The workflow is not part of the required `CI` check.

## One-time setup

### 1. Cloudflare API token

Cloudflare dash → My Profile → API Tokens → Create Token → Custom token:

| type | permission | level |
|---|---|---|
| Account | Cloudflare Tunnel | Edit |
| Account | Access: Apps and Policies | Edit |
| Account | Access: Organizations, Identity Providers, and Groups | Edit |
| Zone | DNS | Edit |
| Zone | Zone | Read |

Account resources: only the account WifiHaven uses. The identity-provider permission is account-wide, so this token can also change the login methods WifiHaven's Access apps use. Zone resources: only the zone in `zone_name`. Store it as the repo secret `CLOUDFLARE_API_TOKEN`.

### 2. HCP Terraform workspace

In app.terraform.io, in the organization you pick: New workspace → CLI-driven → name `kdef-cloudflare`. Then Settings → General → Execution mode → **Local**. Create an API token (a team token scoped to that organization, or a user token) for the `TF_API_TOKEN` secret.

### 3. Google OAuth client

1. Find your Zero Trust team domain: Zero Trust → Settings → Custom Pages (or Team and Resources) shows `<team>.cloudflareaccess.com`.
2. Google Cloud console → pick or create a project → Google Auth Platform (formerly APIs & Services → OAuth consent screen): audience **External**, an app name that covers all your Zero Trust logins (e.g. `Cloudflare Access`), not just kdef, your support email. Publish the app ("In production"); the only scopes Access asks for are the basic `openid`, `email` and `profile`, which need no verification. (Left in Testing, only listed test users can log in and sessions expire after 7 days.)
3. Google Auth Platform → Clients → Create client (or APIs & Services → Credentials → OAuth client ID) → **Web application**:
   - Authorized JavaScript origins: `https://<team>.cloudflareaccess.com`
   - Authorized redirect URIs: `https://<team>.cloudflareaccess.com/cdn-cgi/access/callback`
4. Store the client ID and secret as the repo secrets `GOOGLE_OAUTH_CLIENT_ID` and `GOOGLE_OAUTH_CLIENT_SECRET`.

Before the first apply, check Zero Trust → Settings → Authentication. If the account already has a Google login method, tell whoever maintains this config: it should be imported (`terraform import`) rather than created again, or the login page will show two Google buttons.

After the apply, Zero Trust → Settings → Authentication → Google → **Test** checks the client end to end.

### 4. GitHub repo settings

Settings → Secrets and variables → Actions:

- Secrets: `TF_API_TOKEN`, `CLOUDFLARE_API_TOKEN`, `TF_VAR_ACCESS_EMAILS`, `GOOGLE_OAUTH_CLIENT_ID`, `GOOGLE_OAUTH_CLIENT_SECRET`.
- Variables: `CLOUDFLARE_ACCOUNT_ID`, `TF_CLOUD_ORGANIZATION`.

### 5. Apply

Merge the PR; the `Apply` job creates the tunnel, DNS record, Google login and Access app.

## cloudflared on the host

WifiHaven's connector was installed with `sudo cloudflared service install <token>`, which owns the unit name `cloudflared.service`. **Do not run `cloudflared service install` for kdef**: it targets the same unit and would replace or clash with WifiHaven's. Run kdef's connector as its own unit (recommended) or as a container. Two connectors on one host are fine; each picks its own free metrics port. cloudflared also reads `/etc/cloudflared/config.yml` by default if it exists, so check it is absent (`ls /etc/cloudflared/`); WifiHaven's token-based install doesn't create one.

Get the token on a machine with HCP access:

```sh
cd infra/cloudflare
export TF_CLOUD_ORGANIZATION=<org> TF_WORKSPACE=kdef-cloudflare
terraform login            # once, or export TF_TOKEN_app_terraform_io
terraform init
terraform output -raw tunnel_token
```

`terraform output` only reads state, so it needs no Cloudflare token or other variables.

### Option A: systemd unit (recommended)

Same cloudflared binary WifiHaven uses (from https://pkg.cloudflare.com, kept current by `apt upgrade`). On the host:

```sh
sudo install -d -m 0755 /etc/cloudflared
sudo install -m 0600 /dev/null /etc/cloudflared/kdef.env
sudo sh -c 'printf "TUNNEL_TOKEN=%s\n" "<token>" > /etc/cloudflared/kdef.env'
sudo cp cloudflared-kdef.service /etc/systemd/system/cloudflared-kdef.service   # from this directory
sudo systemctl daemon-reload
sudo systemctl enable --now cloudflared-kdef
systemctl status cloudflared-kdef cloudflared   # both active; cloudflared is WifiHaven's
journalctl -u cloudflared-kdef -n 50            # "Registered tunnel connection" x4
```

Type the token in an interactive shell with a leading space or `HISTCONTROL=ignorespace` set, or paste it with an editor (`sudoedit /etc/cloudflared/kdef.env`), so it doesn't land in shell history. The unit reads it from the env file, so it is not on the command line or in `ps`.

### Option B: container

```sh
docker run -d --name kdef-cloudflared --restart unless-stopped --network host \
  --env-file /etc/cloudflared/kdef.env \
  cloudflare/cloudflared:<version> tunnel --no-autoupdate run
```

Pin `<version>` to a release tag from Docker Hub. `--network host` is what lets the container reach the app on `localhost:<origin_port>`. Don't add it to the `kdef-plex` compose project: `scripts/deploy-plex.sh` rebuilds that on every deploy, and the tunnel should keep running when the app is down so visitors get Cloudflare's error page rather than nothing.

### Check

- `curl -sI https://<hostname>` from anywhere returns a redirect to `<team>.cloudflareaccess.com` (Access is in front).
- In a browser, log in with Google (or a one-time PIN) as an allowed email; the quiz loads. Any other email is refused.
- Cloudflare dash → Zero Trust → Networks → Tunnels: `kdef-home` is Healthy and `wifihaven-home` is unchanged.

