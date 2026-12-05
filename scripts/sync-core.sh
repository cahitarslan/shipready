#!/usr/bin/env bash
# Brings a newer shipready core into an existing project. Bash equivalent of
# scripts/sync-core.ps1; see that file for exactly which files are replaced and which are only
# compared.
#
# Usage: sync-core.sh <project-dir> [--stack <name>] [--force]
set -euo pipefail

usage() { echo "usage: sync-core.sh <project-dir> [--stack <name>] [--force]" >&2; exit 64; }

project="" stack="" force=0
while [ $# -gt 0 ]; do
  case "$1" in
    --stack) stack="${2:-}"; shift 2 ;;
    --force) force=1; shift ;;
    -h|--help) usage ;;
    *) [ -z "$project" ] || usage; project="$1"; shift ;;
  esac
done
[ -n "$project" ] || usage

step() { echo "[sync-core] $*"; }

shipready=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=lib/layout.sh
. "$shipready/scripts/lib/layout.sh"

target=$(cd "$project" && pwd)
[ -f "$target/shipready.json" ] || { echo "not a shipready project (no shipready.json): $target" >&2; exit 1; }
if [ $force -ne 1 ]; then
  status=$(git -C "$target" status --porcelain 2>/dev/null) || { echo "not a git repository: $target (pass --force to sync anyway)" >&2; exit 1; }
  [ -z "$status" ] || { echo "the project has uncommitted changes; commit or stash them first so the sync shows up alone in git diff (or pass --force)" >&2; exit 1; }
fi

from=$(sr_version_get "$target/.shipready/VERSION" commit || true)
[ -n "$from" ] || from="unknown (no .shipready/VERSION)"
if [ -z "$stack" ]; then stack=$(sr_version_get "$target/.shipready/VERSION" stack || true); fi
[ -n "$stack" ] || stack=none

sr_install_core "$shipready" "$target" "$stack"
step "core-owned files replaced: shipready $from -> $(sr_version_get "$target/.shipready/VERSION" commit) (stack $stack)"

differs=""
while IFS=$'\t' read -r dest src; do
  if [ ! -f "$target/$dest" ]; then
    differs="$differs  missing  $dest   (copy from $src)
"
  elif ! cmp -s "$src" "$target/$dest"; then
    differs="$differs  differs  $dest   compare: git diff --no-index \"$src\" \"$target/$dest\"
"
  fi
done < <(sr_merge_files "$shipready" "$stack")
if [ -n "$differs" ]; then
  step "project-owned files that differ from the new shipready source (merge by hand; differences you made on purpose are fine):"
  printf '%s' "$differs"
fi
step 'review with "git status" and "git diff", run preflight, then commit'
