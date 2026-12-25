# Service retry policy

All service and system jobs are configured to keep retrying when a dependency
(router, NAS, another service) is unavailable at boot.

## Policy

### Service jobs

- Task-level restarts are disabled (`restart { attempts = 0, mode = "fail" }`),
  so a failed task fails its allocation.
- The group reschedules a new allocation every 60 seconds forever:

  ```hcl
  reschedule {
    delay          = "60s"
    delay_function = "constant"
    unlimited      = true
  }
  ```

- `update { progress_deadline = "87600h" }` prevents a job that never becomes
  healthy from failing its deployment after the default 10 minutes, which would
  stop the rescheduling.

### System jobs

System jobs do not support `reschedule`, so they use the task restart policy:

```hcl
restart {
  attempts  = 1
  interval  = "60s"
  delay     = "60s"
  mode      = "delay"
}
```

`mode = "delay"` retries forever. Nomad adds up to 25% jitter to task restart
delays, so the actual pause is roughly 60–75 seconds.

### CSI jobs

The CSI plugin jobs are more aggressive because everything that mounts a volume
depends on them:

- `cifs-csi-plugin-controller`: reschedules every 10 seconds.
- `cifs-csi-plugin-node`: task restart delay/interval of 10 seconds.

### Graceful shutdown

Service tasks set `shutdown_delay = "10s"` and `kill_timeout = "30s"` so
Nomad removes them from Consul before stopping the container and stateful
processes have time to exit cleanly.

### Batch/periodic jobs

Backup, update, restore, and health-check jobs keep their normal schedules and
restart policies. They are not part of the indefinite-retry policy.

## Where the policy lives

- Pack-managed services: the `restart`, `reschedule`, and `update` blocks in
  `packs/*/templates/*.nomad.tpl`.
- Non-pack jobs: updated in their source repos (`homelab-infra`,
  `ai-services`, `ai-deployment`, `nomad-mediaserver-infra`).
- Live jobs: applied directly through the Nomad API on 2026-12-25.

`homarr` is defined in `jobs/homarr.nomad.hcl`. The `grampsweb` job file on
disk is untracked in `genealogist` (which has no git remote), so its live
policy is the only copy. Re-apply with the script below if it is ever
re-registered.

## Applying the policy to a job

Use `scripts/apply-retry-policy.py` (Python 3, no dependencies):

```bash
export NOMAD_ADDR=http://nomad.service.consul:4646

# All service and system jobs (60s)
./scripts/apply-retry-policy.py --all

# CSI jobs (10s)
./scripts/apply-retry-policy.py --aggressive \
  cifs-csi-plugin-controller cifs-csi-plugin-node

# Preview without writing
./scripts/apply-retry-policy.py --all --dry-run
```

Re-run the `--all` form after deploying a job from a source that does not
include the policy.