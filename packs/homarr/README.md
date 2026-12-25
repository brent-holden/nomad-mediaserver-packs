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

The pack uses `ghcr.io/homarr-labs/homarr:latest` by default, so restarts pull
the current image. The update job records the latest version in
`nomad/jobs/homarr-version`, a separate variable from the encryption key in
`nomad/jobs/homarr`, so it cannot overwrite the key.

**Upgrade warning:** the v2.17.1 migration fails on a v1 database with
`integrationWidgetSupport[integrationKind] is not iterable`. Test the migration
on a copy of the `homarr-config` volume before deploying `latest` to an
existing v1 installation. The currently running job is kept on the April 2026
v1 build until that migration is validated.

The live job is defined in `jobs/homarr.nomad.hcl`, which reads the encryption
key from the `nomad/jobs/homarr` Nomad variable. The job file uses `latest`;
redeploying it will upgrade the live job and trigger the v2 migration.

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
