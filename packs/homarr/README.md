# Homarr

This pack deploys [Homarr](https://homarr.dev/), a modern and sleek dashboard for your homelab.

## Requirements

- A host volume named `homarr-config` for persistent configuration
- (Optional) A CSI volume named `backup-drive` for backups

## Default Port

Homarr runs on port `7575` by default.

## Variables

See `variables.hcl` for all available configuration options.

## Container image

The default image is pinned to the April 2026 v1 build:

```
ghcr.io/homarr-labs/homarr@sha256:f764f6bc4e3f92b66600bf41c2fa78a90f30a9d1a27531061e43463b5b9415e9
```

Do not switch to `latest` without testing the v1→v2 database migration on a
copy of the `homarr-config` volume. The v2.17.1 migration fails on the
existing v1 database with
`integrationWidgetSupport[integrationKind] is not iterable`.

The live job is also defined in `jobs/homarr.nomad.hcl`, which reads the
encryption key from the `nomad/jobs/homarr` Nomad variable.

The update job writes the version to `nomad/jobs/homarr-version`, a separate
variable, so it cannot overwrite the encryption key. Because the image is
pinned and the template no longer includes the `DOCKER_IMAGE_VERSION` trigger,
version updates do not restart Homarr; upgrades are deliberate.

## Usage

The live job is defined in `jobs/homarr.nomad.hcl`:

```bash
nomad job run jobs/homarr.nomad.hcl
```

It reads the encryption key from the `nomad/jobs/homarr` Nomad variable.

Alternatively, deploy the pack (which also creates the backup and update jobs
by default):

```bash
nomad-pack run packs/homarr --var secret_encryption_key=<64-char-hex>
```

Pass `-var enable_backup=false -var enable_update=false` to deploy only the
main service.
