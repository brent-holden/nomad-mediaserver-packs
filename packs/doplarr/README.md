# Doplarr

This pack deploys [Doplarr](https://github.com/brent-holden/doplarr_rs), a
Discord/Slack bot for requesting media through Radarr, Sonarr, and Seerr.

## Requirements

- No persistent config volume is needed. Configuration is passed entirely
  through environment variables and Nomad variables.
- A Discord bot token, or Slack bot and app tokens.
- At least one backend (Radarr, Sonarr, or Seerr) with its URL and API key.

## Network

Doplarr uses host networking and does not expose an inbound port. It connects
outbound to Discord/Slack and to the configured backends.

## Usage

Set the tokens and backend configuration in the `nomad/jobs/doplarr` Nomad
variable first (see the main README for the full variable list), then deploy:

```bash
nomad-pack run doplarr --registry=mediaserver
```

## Jobs Created

| Job | Description | Controlled By |
|-----|-------------|---------------|
| `doplarr` | Doplarr bot | Always created |

This pack has no backup, update, or restore jobs.

## Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `image` | Doplarr image | `ghcr.io/brent-holden/doplarr_rs:latest` |
| `timezone` | Container timezone | `America/New_York` |
| `cpu` | CPU allocation (MHz) | `200` |
| `memory` | Memory allocation (MB) | `256` |
| `log_level` | Log level | `info` |
| `public_followup` | Make request confirmations visible to the channel | `true` |
| `discord_token` | Discord bot token | `""` |
| `slack_bot_token` | Slack bot token (`xoxb-...`) | `""` |
| `slack_app_token` | Slack app-level token (`xapp-...`) | `""` |
| `radarr_url` / `radarr_api_key` | Radarr backend connection | `""` |
| `sonarr_url` / `sonarr_api_key` | Sonarr backend connection | `""` |
| `seerr_url` / `seerr_api_key` | Seerr backend connection | `""` |
| `register_consul_service` | Register with Consul | `true` |
| `consul_service_name` | Consul service name | `doplarr` |

See `variables.hcl` for the full set of backend options (quality profiles,
root folders, monitor types, and Seerr options).