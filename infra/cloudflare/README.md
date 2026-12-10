# Cloudflare: public hostname for kdef behind Access

This Terraform puts kdef, running on the home (Plex) server, on a public hostname without opening any inbound port:

- **Tunnel** `kdef-home` (`tunnel.tf`), dedicated to kdef. It is remotely managed: its ingress (`hostname` → `http://localhost:<origin_port>`, everything else → 404) lives in Cloudflare, so the host only needs the connector token. The WifiHaven tunnel (`wifihaven-home`, in the wifihaven repo) on the same host is not touched by anything here.
- **DNS**: a proxied CNAME `hostname` → `<tunnel-id>.cfargotunnel.com` (`tunnel.tf`).
- **Access** (`access.tf`): a self-hosted Access app on `hostname` with one allow policy for the emails in `access_emails`. kdef itself has no passwords, so this is the only gate. Visitors log in with any login method enabled on the account: Google, or a One-time PIN emailed to them as a fallback. Either way they must be on the allow-list. Those login methods are set up by hand in Zero Trust → Settings → Authentication and shared by every Access app on the account, so this config doesn't manage them and the app doesn't restrict `allowed_idps`. Sessions last 30 days (`session_duration`).

Not managed here: the zone, Zero Trust onboarding (already done for WifiHaven on the same account), the API tokens, and cloudflared on the host (below).

## Inputs

| variable | where it comes from |
|---|---|
| `zone_name`, `hostname`, `origin_port` | `terraform.tfvars` (committed) |
| `account_id` | repo variable `CLOUDFLARE_ACCOUNT_ID` → `TF_VAR_account_id` |
| `access_emails` | repo secret `TF_VAR_ACCESS_EMAILS` → `TF_VAR_access_emails`, addresses separated by commas, spaces or newlines, such as `a@example.com,b@example.com` (a JSON list works too) |

These stay out of the repo because it is public, and all are `sensitive`, so plans print them redacted.

`origin_port` is the port kdef publishes on the host: 8088 on the Plex host (`docs/deploy-plex.md`, `--port`). cloudflared runs on the host, so the origin is `localhost`.

## State: Cloudflare R2

State lives in the R2 bucket `kdef-terraform-state` at `infra/cloudflare/terraform.tfstate`, through Terraform's S3 backend (`main.tf`). The bucket is created by hand, because it has to exist before the first `terraform init`. Settings come from the environment:

- `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`: an R2 API token for that bucket. In CI these are the secrets `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY`.
- `AWS_ENDPOINT_URL_S3`: `https://<account-id>.r2.cloudflarestorage.com`. CI builds it from the `CLOUDFLARE_ACCOUNT_ID` variable, so the account ID stays out of the repo.

Locking uses Terraform's lock file (`use_lockfile`, Terraform 1.10+): a `.tflock` object next to the state, created with a conditional write. The workflow also runs one job at a time. If a run is killed mid-apply, the lock object can stay behind; `terraform force-unlock <id>` removes it.

The state holds a secret (the tunnel secret and connector token), so keep the bucket private and its token scoped to it.

Two R2 rules for this bucket, from the R2 research in WifiHaven issue #3037:

- **No R2 Bucket Locks** on it. With one, a conflicting write gets HTTP 409 instead of the 412 that Terraform reads as "locked", so locking breaks.
- **No lifecycle expiry** on it. R2 has no object versioning, so there is no undo for a lost or overwritten state; `terraform state pull > backup.tfstate` before risky changes is the safety net.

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
| Zone | DNS | Edit |
| Zone | Zone | Read |

Account resources: only the account WifiHaven uses. Zone resources: only the zone in `zone_name`. Store it as the repo secret `CLOUDFLARE_API_TOKEN`.

### 2. R2 bucket and token

1. Cloudflare dash → R2 → Create bucket → `kdef-terraform-state` (default location, no public access, no bucket lock or lifecycle rules).
2. R2 → Manage API tokens → Create API token → **Object Read & Write**, applied to the bucket `kdef-terraform-state` only. Copy the Access Key ID and Secret Access Key into the secrets `R2_ACCESS_KEY_ID` and `R2_SECRET_ACCESS_KEY`.

### 3. GitHub repo settings

Settings → Secrets and variables → Actions:

- Secrets: `CLOUDFLARE_API_TOKEN`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `TF_VAR_ACCESS_EMAILS`.
- Variable: `CLOUDFLARE_ACCOUNT_ID`.

### 4. Apply

Merge the PR; the `Apply` job creates the tunnel, DNS record and Access app.

## cloudflared on the host

WifiHaven's connector was installed with `sudo cloudflared service install <token>`, which owns the unit name `cloudflared.service`. **Do not run `cloudflared service install` for kdef**: it targets the same unit and would replace or clash with WifiHaven's. Run kdef's connector as its own unit (recommended) or as a container. Two connectors on one host are fine; each picks its own free metrics port. cloudflared also reads `/etc/cloudflared/config.yml` by default if it exists, so check it is absent (`ls /etc/cloudflared/`); WifiHaven's token-based install doesn't create one.

Get the token on a machine with the R2 key pair:

```sh
cd infra/cloudflare
export AWS_ACCESS_KEY_ID=<r2-key-id> AWS_SECRET_ACCESS_KEY=<r2-secret>
export AWS_ENDPOINT_URL_S3=https://<account-id>.r2.cloudflarestorage.com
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

