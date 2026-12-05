#!/usr/bin/env bash
# Creates a new project from shipready core plus a stack pack, in one command.
# Bash equivalent of scripts/new-project.ps1; see that file for the full list of steps.
#
# Usage: new-project.sh <path> [--stack dotnet-react] [--skip-install] [--no-commit]
set -euo pipefail

usage() { echo "usage: new-project.sh <path> [--stack <name>] [--skip-install] [--no-commit]" >&2; exit 64; }

target="" stack="dotnet-react" install=1 commit=1
while [ $# -gt 0 ]; do
  case "$1" in
    --stack) stack="${2:-}"; shift 2 ;;
    --skip-install) install=0; shift ;;
    --no-commit) commit=0; shift ;;
    -h|--help) usage ;;
    *) [ -z "$target" ] || usage; target="$1"; shift ;;
  esac
done
[ -n "$target" ] || usage

step() { echo "[new-project] $*"; }

shipready=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=lib/layout.sh
. "$shipready/scripts/lib/layout.sh"
[ -d "$shipready/stacks/$stack/template" ] || { echo "stack pack not found: stacks/$stack (expected a template/ folder)" >&2; exit 1; }

if [ -d "$target" ] && [ -n "$(ls -A "$target" 2>/dev/null)" ]; then
  echo "target exists and is not empty: $target" >&2; exit 1
fi
mkdir -p "$target"
target=$(cd "$target" && pwd)

# 1. Layout (shared with export-template).
step "copying stacks/$stack/template and core -> $target"
sr_new_layout "$shipready" "$target" "$stack"

cd "$target"

# 2. Git.
step "git init"
git init --quiet --initial-branch=main

# 3. Dependencies, local secrets, hooks.
if [ "$install" = 1 ]; then bash .shipready/scripts/first-run.sh; else bash .shipready/scripts/first-run.sh --skip-install; fi

# 4. First commit.
if [ "$commit" = 1 ]; then
  step "initial commit (runs the pre-commit hooks)"
  git add --all
  git commit --quiet -m "chore: create project from shipready $stack" || echo "warning: initial commit failed (see above); fix it and commit yourself" >&2
fi

step "done: $target"
