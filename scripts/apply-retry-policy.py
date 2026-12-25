#!/usr/bin/env python3
"""Apply the standard indefinite retry policy to Nomad service/system jobs.

Service jobs:
  - disable in-place task restarts so a failed task fails its allocation
  - reschedule the allocation every 60s forever (constant delay)
  - set a 10-year progress deadline so boot-time failures don't fail the
    deployment after 10 minutes

System jobs (no reschedule block):
  - restart the task forever in "delay" mode, roughly every 60s
    (Nomad adds up to 25% jitter to task restart delays)

Use --aggressive for jobs that should retry every 10s (e.g. CSI plugins).

Examples:
  NOMAD_ADDR=http://nomad.service.consul:4646 ./apply-retry-policy.py --all
  ./apply-retry-policy.py --aggressive cifs-csi-plugin-controller cifs-csi-plugin-node
  ./apply-retry-policy.py --dry-run --all
"""

import argparse
import json
import os
import sys
import urllib.request

PROGRESS_DEADLINE_NS = 87600 * 3600 * 1000000000  # 10 years
READONLY_FIELDS = [
    'CreateIndex', 'ModifyIndex', 'JobModifyIndex', 'SubmitDate', 'SubmitTime',
    'Status', 'StatusDescription', 'JobSummary', 'DeploymentStatus',
    'DeploymentStatusDescription', 'Stable', 'NoShutdownDelay', 'Version',
    'NomadTokenID',
]


def api(method, path, body=None):
    addr = os.environ.get('NOMAD_ADDR', 'http://127.0.0.1:4646').rstrip('/')
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(addr + path, data=data, method=method)
    req.add_header('Content-Type', 'application/json')
    token = os.environ.get('NOMAD_TOKEN')
    if token:
        req.add_header('X-Nomad-Token', token)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode() or '{}')


def apply_policy(job, aggressive=False):
    delay_s = 10 if aggressive else 60
    delay_ns = delay_s * 1000000000

    for group in job.get('TaskGroups', []):
        if job['Type'] == 'service':
            group['RestartPolicy'] = {
                'Attempts': 0,
                'Delay': 15000000000,
                'Interval': 1800000000000,
                'Mode': 'fail',
                'RenderTemplates': False,
            }
            group['ReschedulePolicy'] = {
                'Attempts': 0,
                'Delay': delay_ns,
                'DelayFunction': 'constant',
                'Interval': 0,
                'MaxDelay': delay_ns,
                'Unlimited': True,
            }
            update = group.get('Update') or {}
            update['ProgressDeadline'] = PROGRESS_DEADLINE_NS
            group['Update'] = update
        elif job['Type'] == 'system':
            group['RestartPolicy'] = {
                'Attempts': 1,
                'Delay': delay_ns,
                'Interval': delay_ns,
                'Mode': 'delay',
                'RenderTemplates': False,
            }
        else:
            continue

        for task in group.get('Tasks', []):
            task['RestartPolicy'] = dict(group['RestartPolicy'])

    return job


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('jobs', nargs='*', help='Job IDs to update')
    parser.add_argument('--all', action='store_true',
                        help='Update every service and system job')
    parser.add_argument('--aggressive', action='store_true',
                        help='Use a 10s retry delay (for CSI jobs)')
    parser.add_argument('--dry-run', action='store_true',
                        help='Show jobs that would be updated without writing')
    args = parser.parse_args()

    if args.all:
        jobs = [j['ID'] for j in api('GET', '/v1/jobs')
                if j.get('Type') in ('service', 'system')]
    else:
        jobs = args.jobs

    if not jobs:
        parser.error('provide job IDs or --all')

    for job_id in jobs:
        job = api('GET', '/v1/job/' + job_id)
        job = apply_policy(job, aggressive=args.aggressive)
        for field in READONLY_FIELDS:
            job.pop(field, None)
        if args.dry_run:
            print('would update', job_id)
            continue
        resp = api('POST', '/v1/jobs', {'Job': job})
        print('updated', job_id, 'eval', resp.get('EvalID'))


if __name__ == '__main__':
    main()