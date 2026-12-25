#!/bin/bash
# repair-overlay-links.sh
#
# Restore missing containers/storage overlay "link" symlinks.
#
# containers/storage keeps each layer's short link ID in
#   <overlay>/<layer-id>/link
# and expects a symlink
#   <overlay>/l/<link-id> -> ../<layer-id>/diff
# for every layer. If the l/ directory is lost or recreated empty (seen on
# these hosts after reboot with podman 6.2.0 / containers/storage 1.65.1),
# image metadata still references the links but container creation fails with:
#   readlink /var/lib/containers/storage/overlay/l/<id>: no such file or directory
#
# This script rebuilds only missing symlinks from the authoritative per-layer
# "link" files. It never deletes or repoints existing links, and it does not
# touch image/container data. Safe to run repeatedly.
#
# Usage:
#   sudo ./repair-overlay-links.sh [--dry-run] [overlay-dir]
#
#   overlay-dir defaults to /var/lib/containers/storage/overlay
#
# Exit status: 0 on success, 1 if any link could not be restored.

set -u

DRY_RUN=0
OVERLAY_DIR=""

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help)
      sed -n '2,25p' "$0"
      exit 0
      ;;
    *) OVERLAY_DIR="$arg" ;;
  esac
done

OVERLAY_DIR="${OVERLAY_DIR:-/var/lib/containers/storage/overlay}"
LINK_DIR="$OVERLAY_DIR/l"

if [ "$(id -u)" -ne 0 ]; then
  echo "error: must run as root (use sudo)" >&2
  exit 1
fi

if [ ! -d "$OVERLAY_DIR" ]; then
  echo "error: overlay dir not found: $OVERLAY_DIR" >&2
  exit 1
fi

if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$LINK_DIR" || exit 1
fi

restored=0
already_ok=0
problems=0

for linkfile in "$OVERLAY_DIR"/*/link; do
  [ -f "$linkfile" ] || continue
  layer_dir=${linkfile%/link}
  layer_id=${layer_dir##*/}
  link_id=$(cat "$linkfile" 2>/dev/null) || continue
  [ -n "$link_id" ] || continue

  target="../$layer_id/diff"
  link_path="$LINK_DIR/$link_id"

  if [ -L "$link_path" ]; then
    current=$(readlink "$link_path")
    if [ "$current" = "$target" ]; then
      already_ok=$((already_ok + 1))
    else
      echo "MISMATCH $link_path -> $current (expected $target)"
      problems=$((problems + 1))
    fi
  elif [ -e "$link_path" ]; then
    echo "NOT-A-SYMLINK $link_path"
    problems=$((problems + 1))
  elif [ "$DRY_RUN" -eq 1 ]; then
    echo "WOULD-RESTORE $link_path -> $target"
    restored=$((restored + 1))
  elif ln -s "$target" "$link_path" 2>/dev/null; then
    restored=$((restored + 1))
  else
    echo "FAILED $link_path -> $target"
    problems=$((problems + 1))
  fi
done

if [ "$DRY_RUN" -eq 1 ]; then
  echo "dry-run: would restore=$restored already_ok=$already_ok problems=$problems"
else
  echo "restored=$restored already_ok=$already_ok problems=$problems"
fi

[ "$problems" -eq 0 ]