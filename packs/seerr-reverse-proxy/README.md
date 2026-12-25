# Seerr Reverse Proxy

This pack deploys a [Caddy](https://caddyserver.com/) reverse proxy in front of
Seerr, terminating HTTPS for a public DNS name and forwarding to the Seerr
service on the same host.

## Requirements

- A host volume named `seerr-config` (shared with the Seerr pack so the proxy
  is scheduled on the same node)
- A DNS name that resolves to the Nomad client running the proxy
- The Seerr pack deployed and listening on port `5055`

## Default Ports

- HTTP: `80` (redirects to HTTPS)
- HTTPS: `443`

## Usage

```bash
nomad-pack run seerr-reverse-proxy --registry=mediaserver \
  --var dns_name=requests.example.com
```

## Jobs Created

| Job | Description | Controlled By |
|-----|-------------|---------------|
| `seerr-reverse-proxy` | Caddy reverse proxy for Seerr | Always created |

## Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `dns_name` | Public DNS name for HTTPS (required) | none |
| `upstream_address` | Address of the Seerr service | `localhost` |
| `upstream_port` | Seerr port | `5055` |
| `http_port` | HTTP port (HTTPS redirect) | `80` |
| `https_port` | HTTPS port | `443` |
| `image` | Caddy image | `docker.io/library/caddy:alpine` |
| `cpu` | CPU allocation (MHz) | `200` |
| `memory` | Memory allocation (MB) | `128` |
| `config_volume_name` | Host volume used to co-locate with Seerr | `seerr-config` |
| `register_consul_service` | Register the proxy with Consul | `true` |
| `consul_service_name` | Consul service name | `seerr-proxy` |

## Access

After deployment, access Seerr at `https://<dns_name>`. Caddy obtains and
renews the TLS certificate automatically.