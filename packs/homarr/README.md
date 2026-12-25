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

## Migrating from v1 to v2

The v2.17.1 migration fails on a v1 database that still contains the legacy
integration kinds removed in v2 (`github`, `dockerHub`, `gitlab`, `npm`,
`codeberg`, `linuxServerIO`, `gitHubContainerRegistry`, `quay`, `searchCh`):

```
Migration failed TypeError: integrationWidgetSupport[integrationKind] is not iterable
```

Before deploying v2 to an existing v1 volume:

1. Back up the `homarr-config` volume.
2. Stop the homarr job.
3. Delete the unsupported rows from the `integration` table in
   `db/db.sqlite` (they have no references in v2):

   ```sql
   DELETE FROM integration WHERE kind IN (
     'github', 'dockerHub', 'gitlab', 'npm', 'codeberg',
     'linuxServerIO', 'gitHubContainerRegistry', 'quay', 'searchCh'
   );
   ```

4. Deploy the job; v2 runs the migration and starts normally.

This was performed on the live volume on 2026-12-25 (backup:
`/root/homarr-config-backup-20261225-premigration-live.tgz` on polaris). The
live job now runs v2.17.1.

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
