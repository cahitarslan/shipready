#!/usr/bin/env bash
# Writes a GitHub template repository's contents: shipready core already adopted, optionally with
# a stack pack. Bash equivalent of scripts/export-template.ps1; see that file for the details.
#
# Usage: export-template.sh --out <dir> [--stack <name>] [--force] [--allow-dirty]
#   no --stack      the technology-agnostic template
#   --force         delete everything in <dir> except .git first (regenerate a template checkout)
#   --allow-dirty   export from a checkout with uncommitted changes (VERSION says dirty=true)
# The output never runs secret setup, git init, lefthook install or a commit; the person who uses
# the template runs .shipready/scripts/first-run.sh (or .ps1) for that.
set -euo pipefail

usage() { echo "usage: export-template.sh --out <dir> [--stack <name>] [--force] [--allow-dirty]" >&2; exit 64; }

out="" stack="none" force=0 allow_dirty=0
while [ $# -gt 0 ]; do
  case "$1" in
    --out) out="${2:-}"; shift 2 ;;
    --stack) stack="${2:-}"; shift 2 ;;
    --force) force=1; shift ;;
    --allow-dirty) allow_dirty=1; shift ;;
    -h|--help) usage ;;
    *) usage ;;
  esac
done
[ -n "$out" ] || usage
[ -n "$stack" ] || stack=none

step() { echo "[export-template] $*"; }

shipready=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=lib/layout.sh
. "$shipready/scripts/lib/layout.sh"

if [ "$stack" != none ] && [ ! -d "$shipready/stacks/$stack/template" ]; then
  echo "stack pack not found: stacks/$stack (expected a template/ folder)" >&2; exit 1
fi

read -r commit dirty < <(sr_source_version "$shipready")
if [ "$dirty" = true ] && [ $allow_dirty -ne 1 ]; then
  echo "the shipready checkout has uncommitted or untracked changes; commit them first (or pass --allow-dirty for a trial export)" >&2
  exit 1
fi

mkdir -p "$out"
target=$(cd "$out" && pwd)
case "$shipready/" in
  "${target%/}/"*) echo "the output folder must not be the shipready checkout or one of its parents: $target" >&2; exit 1 ;;
esac

if [ -n "$(ls -A "$target" | grep -vx '.git' || true)" ]; then
  if [ $force -ne 1 ]; then
    echo "output folder is not empty (only a .git folder is allowed): $target; pass --force to regenerate it" >&2; exit 1
  fi
  step "removing the previous contents of $target (keeping .git)"
  find "$target" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
fi

label="$stack"; [ "$stack" = none ] && label="technology-agnostic"
step "writing the $label template to $target"
sr_new_layout "$shipready" "$target" "$stack" template

count=$(find "$target" -path "$target/.git" -prune -o -type f -print | wc -l | tr -d ' ')
step "done: $count files, source commit $commit (dirty=$dirty), stack $stack"
step 'next: commit and push this folder to the template repository; users run .shipready/scripts/first-run after "Use this template"'
