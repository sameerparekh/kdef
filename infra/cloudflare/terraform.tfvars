# Non-secret inputs. account_id and access_emails come from the environment
# (variables.tf, README.md) because this repo is public.

zone_name   = "brenn.app"
hostname    = "kdef.brenn.app"
origin_port = 8088 # docs/deploy-plex.md: the Plex deploy publishes kdef on 8088
