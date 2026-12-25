#!/bin/bash
# Install the overlay-link repair mitigation on a Nomad client.
# Run as root from a checkout of this repo:
#   sudo ./scripts/install-overlay-link-repair.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "error: run as root (sudo)" >&2
  exit 1
fi

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

install -m 0755 "$SCRIPT_DIR/repair-overlay-links.sh" /usr/local/sbin/repair-overlay-links.sh
install -m 0644 "$SCRIPT_DIR/systemd/overlay-link-repair.service" /etc/systemd/system/overlay-link-repair.service
install -m 0644 "$SCRIPT_DIR/systemd/overlay-link-repair.timer" /etc/systemd/system/overlay-link-repair.timer
install -d -m 0755 /etc/tmpfiles.d
install -m 0644 "$SCRIPT_DIR/tmpfiles/overlay-support-cache.conf" /etc/tmpfiles.d/overlay-support-cache.conf

systemd-tmpfiles --create /etc/tmpfiles.d/overlay-support-cache.conf
systemctl daemon-reload
systemctl enable --now overlay-link-repair.timer
systemctl start overlay-link-repair.service

echo "=== timer ==="
systemctl --no-pager --full status overlay-link-repair.timer | head -6
echo "=== last repair ==="
journalctl -u overlay-link-repair.service -n 3 --no-pager | tail -3
