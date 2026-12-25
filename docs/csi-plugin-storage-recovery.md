# CSI plugin won't start: containers/storage overlay link loss

Incident date: 2026-12-25
Hosts: `aurora.lan.eventide.network`, `polaris.lan.eventide.network`
Plugin: `registry.k8s.io/sig-storage/smbplugin:v1.19.1` (CSI plugin ID `cifs`);
upgraded to `v1.20.4` after the incident (see below)

## Symptom

Both CSI jobs were failing and could not start:

- `cifs-csi-plugin-controller` (service)
- `cifs-csi-plugin-node` (system)

Allocation failures showed:

```
Driver Failure  rpc error: code = Unknown desc = failed to start task,
  could not create container: cannot create container, status code: 500:
  {"cause":"no such file or directory","message":"readlink
  /var/lib/containers/storage/overlay/l/4Z4T7GY46BHWMUO5DEYCLMPFBZ:
  no such file or directory","response":500}
```

`podman image inspect` and `podman create` failed the same way for the
smbplugin image, and for many other images that were not currently in use.

## Root cause

This is host container-storage damage, not a CSI or Nomad problem.

- The hosts run podman 6.2.0, which vendors `go.podman.io/storage` v1.65.1.
- The overlay driver tracks each layer with a short link ID stored in
  `/var/lib/containers/storage/overlay/<layer>/link` and a symlink at
  `/var/lib/containers/storage/overlay/l/<link-id>` pointing to the layer's
  `diff` directory. Image `lower` files reference layers through those `l/`
  symlinks.
- At boot the overlay support check runs from an empty tmpfs cache. In
  v1.65.1, `checkAndRecordOverlaySupport()` removes `l/` (and tries to remove
  the storage home) when the check errors. The next successful storage init
  recreates `l/` empty, orphaning every image's layer links.
- v1.65.1 has no recovery path: `getLowerLayerIDs()` calls `os.Readlink` on
  the missing link and returns the error. Older storage versions (v1.57–v1.59)
  had `recreateSymlinks()` self-healing for exactly this "lost the symlinks
  during a sudden reboot" case; current upstream `main` has it again.
- Running containers keep working because their layers are already mounted.
  Images only fail when a container must be created again. That is why the
  CSI plugin (and other idle images) broke after the reboot while most
  running services recovered.

Observed state before repair:

| Host | `l/` symlinks | layer `link` files |
|------|---------------|--------------------|
| aurora | 27 | 340 |
| polaris | 71 | 2265 |

## Fix

### 1. Confirm the diagnosis

```bash
sudo podman image inspect registry.k8s.io/sig-storage/smbplugin:v1.19.1
# Error: readlink /var/lib/containers/storage/overlay/l/<id>: no such file or directory
```

### 2. Restore the missing layer links (preferred)

The layer directories and their `link` files are intact, so the symlinks can
be rebuilt exactly, without re-pulling images or changing versions:

```bash
sudo ./scripts/repair-overlay-links.sh --dry-run   # preview
sudo ./scripts/repair-overlay-links.sh             # apply
```

Result on 2026-12-25:

- aurora: `restored=299 already_ok=27 problems=0`
- polaris: `restored=2194 already_ok=71 problems=0`

For a single image, removing and re-pulling it also works, but that changes
the image to whatever the tag currently points to:

```bash
sudo podman rmi registry.k8s.io/sig-storage/smbplugin:v1.19.1
sudo podman pull registry.k8s.io/sig-storage/smbplugin:v1.19.1
```

### 3. Start the CSI jobs

The jobs had been stopped after the failures, so they needed `job start`
(not just a re-run):

```bash
nomad job start cifs-csi-plugin-controller
nomad job start cifs-csi-plugin-node
```

## Verification

```bash
nomad plugin status cifs
# Controllers Healthy = 1, Nodes Healthy = 2

nomad job status cifs-csi-plugin-controller   # running
nomad job status cifs-csi-plugin-node         # running

nomad volume status media-drive
# Schedulable = true, Controllers/Nodes healthy, allocations running
```

After the repair, `radarr`, `grampsweb`, and `fileflows` allocations using
the `media-drive` CSI volume were running, and every image referenced by a
registered Nomad job passed `podman image inspect` on both hosts.

## Mitigation installed (2026-12-25)

Both Nomad clients now have two layers of mitigation, installed by
`scripts/install-overlay-link-repair.sh`:

1. **Prevention** — `scripts/tmpfiles/overlay-support-cache.conf` pre-seeds
   `/run/containers/storage/overlay/overlay-true` via systemd-tmpfiles. The
   cache lives in tmpfs, so it is empty after reboot; pre-seeding makes
   `checkAndRecordOverlaySupport()` return the cached positive result and
   skip the support test that deletes `l/` on error. This is safe on these
   hosts because overlay support is known-good (xfs backing store, d_type,
   kernel `overlay` module).
2. **Self-healing** — `scripts/systemd/overlay-link-repair.timer` runs
   `/usr/local/sbin/repair-overlay-links.sh` at boot + 2 min and every 5 min
   (`scripts/systemd/overlay-link-repair.service`). This covers link loss from
   other causes, such as image removal.

Verify with:

```bash
ls -l /run/containers/storage/overlay/overlay-true
systemctl status overlay-link-repair.timer
journalctl -u overlay-link-repair.service -n 5
```

The timer also heals link loss from image removal. On 2026-12-25, `podman rmi`
of the termix image removed 322 `l/` symlinks still referenced by other
images; the repair restored them (`restored=322 already_ok=18 problems=0`).

### Why not wipe all images on reboot?

Re-pulling everything on boot is a sledgehammer, not a fix:

- polaris has 354 images (hundreds of GB); re-pulling them every boot is slow
  and can hit registry rate limits.
- Several images are local-only or pinned to old tags/digests that may no
  longer exist upstream (e.g. the homarr rollback digest, old CSI images,
  `localhost/openclaw-dashboard`). A wipe would permanently lose them.
- It does not fix the support-check bug; it just hides it until the next pull
  is interrupted.

Pre-seeding the cache plus the repair timer addresses the actual failure
without touching image data.

## Prevention / follow-up

The `l/` wipe can recur on the next boot if the overlay support check errors.
Until a podman/containers-storage build with link self-healing is available:

1. Keep the `overlay-link-repair.timer` mitigation enabled on every Nomad
   client. It is idempotent and cheap.
2. Alert if `find /var/lib/containers/storage/overlay -mindepth 2 -maxdepth 2
   -name link | wc -l` is much larger than
   `ls /var/lib/containers/storage/overlay/l | wc -l`.
3. Do not use `podman system reset` as a fix; it would delete all images and
   containers on the host.

An upstream fix belongs in containers/storage: v1.65.1 should restore the
`recreateSymlinks()` recovery that v1.59 had.

## Related: homarr v2 migration failure (2026-12-25)

While auditing all services, homarr was crash-looping on the `latest`
(v2.17.1, 2026-12-19) image with:

```
Migration failed TypeError: integrationWidgetSupport[integrationKind] is not iterable
ERROR: DB migrations failed, aborting startup
```

The data volume was last used by an April 2026 v1 build, so this is a v1→v2
migration failure, not storage. Actions taken:

- Backed up the `homarr-config` host volume on polaris to
  `/root/homarr-config-backup-20261225.tgz`.
- Pinned the job to the previous working image by digest:
  `ghcr.io/homarr-labs/homarr@sha256:f764f6bc4e3f92b66600bf41c2fa78a90f30a9d1a27531061e43463b5b9415e9`.
- Captured the job in `jobs/homarr.nomad.hcl` (encryption key moved to the
  `nomad/jobs/homarr` Nomad variable).
- Verified HTTP 200 on port 7575.

The pack and job definitions now use `ghcr.io/homarr-labs/homarr:latest` per
the "latest unless pinning is required" policy. On 2026-12-25 the live job
was migrated to v2.17.1 by deleting the nine legacy integration rows that
v2 no longer supports, then redeploying `jobs/homarr.nomad.hcl`. The
pre-migration backup is `/root/homarr-config-backup-20261225-premigration-live.tgz`
on polaris. The v2 instance serves HTTP 200 with the original user, board,
and items intact.

## SMB driver upgrade (2026-12-25)

After the incident, the plugin was upgraded from v1.19.1 to v1.20.4, the
latest upstream release. The v1.20.x series contains security/CVE fixes and
sidecar updates; no CSI interface changes affecting Nomad were identified.
The controller and both node plugins reported healthy after the rolling
update, and existing CSI volume mounts stayed up. The version is set in
`nomad-mediaserver-infra` (`csi_smb_image`) and `nomad-csi-cifs`.