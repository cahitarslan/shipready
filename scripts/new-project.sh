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
core="$shipready/core"
pack="$shipready/stacks/$stack"
template="$pack/template"
[ -d "$template" ] || { echo "stack pack not found: $pack (expected a template/ folder)" >&2; exit 1; }

if [ -d "$target" ] && [ -n "$(ls -A "$target" 2>/dev/null)" ]; then
  echo "target exists and is not empty: $target" >&2; exit 1
fi
mkdir -p "$target"
target=$(cd "$target" && pwd)

# 1. Template, without local build output or secrets.
step "copying stacks/$stack/template -> $target"
(cd "$template" && tar cf - \
  --exclude=bin --exclude=obj --exclude=node_modules --exclude=dist --exclude=secrets \
  --exclude=TestResults --exclude=test-results --exclude=playwright-report --exclude=.vs \
  --exclude=./.env --exclude=preflight-report.md .) | (cd "$target" && tar xf -)

# 2. Core.
step "adding core: .shipready/, .claude/, lefthook.yml, workflows"
mkdir -p "$target/.shipready" "$target/.claude/hooks" "$target/.claude/agents" "$target/.github/workflows" "$target/docs/adr"
cp -r "$core/." "$target/.shipready/"
cp "$core/claude/settings.json" "$target/.claude/settings.json"
cp "$core/claude/hooks/"*.sh "$target/.claude/hooks/"
cp "$core/claude/agents/security-reviewer.md" "$target/.claude/agents/"
cp "$core/lefthook.yml" "$target/lefthook.yml"
cp "$core/ci/shipready-security.yml" "$target/.github/workflows/shipready-security.yml"
cp "$core/adr/0000-template.md" "$target/docs/adr/0000-template.md"

# 3. Pack CI, falling back to the core templates.
if [ -f "$pack/ci/ci.yml" ]; then cp "$pack/ci/ci.yml" "$target/.github/workflows/ci.yml"; else cp "$core/ci/ci.template.yml" "$target/.github/workflows/ci.yml"; fi
if [ -f "$pack/ci/dependabot.yml" ]; then cp "$pack/ci/dependabot.yml" "$target/.github/dependabot.yml"; else cp "$core/ci/dependabot.yml" "$target/.github/dependabot.yml"; fi

# 4. A user-secrets ID of its own.
new_guid() {
  if command -v uuidgen >/dev/null 2>&1; then uuidgen | tr 'A-Z' 'a-z'
  else od -An -N16 -tx1 /dev/urandom | tr -d ' \n' | sed -E 's/(.{8})(.{4})(.{4})(.{4})(.{12})/\1-\2-\3-\4-\5/'; fi
}
find "$target" -name '*.csproj' -not -path '*/node_modules/*' | while read -r proj; do
  if grep -q '<UserSecretsId>' "$proj"; then
    sed -i.bak -E "s#<UserSecretsId>[^<]*</UserSecretsId>#<UserSecretsId>$(new_guid)</UserSecretsId>#" "$proj" && rm -f "$proj.bak"
  fi
done

cd "$target"

# 5. Dependencies.
if [ "$install" = 1 ]; then
  if [ -f .config/dotnet-tools.json ]; then step "dotnet tool restore"; dotnet tool restore; fi
  if ls ./*.slnx >/dev/null 2>&1; then step "dotnet restore"; dotnet restore; fi
  if [ -f web/package-lock.json ]; then step "npm ci (web)"; npm ci --prefix web --no-audit --no-fund; fi
fi

# 6. Local secrets.
if [ -f scripts/setup-secrets.sh ]; then step "creating local secrets"; bash scripts/setup-secrets.sh; fi

# 7. Git and hooks.
step "git init and lefthook install"
git init --quiet --initial-branch=main
lefthook_bin=""
if command -v lefthook >/dev/null 2>&1; then
  lefthook_bin=lefthook
elif [ -n "${LOCALAPPDATA:-}" ]; then
  base="$LOCALAPPDATA"; command -v cygpath >/dev/null 2>&1 && base=$(cygpath -u "$base")
  for c in "$base/Microsoft/WinGet/Links/lefthook.exe" "$base"/Microsoft/WinGet/Packages/evilmartians.lefthook_*/lefthook.exe; do
    if [ -x "$c" ]; then lefthook_bin="$c"; break; fi
  done
fi
if [ -n "$lefthook_bin" ]; then "$lefthook_bin" install; else echo "warning: lefthook not found; install it, then run 'lefthook install'" >&2; fi

if [ "$commit" = 1 ]; then
  step "initial commit (runs the pre-commit hooks)"
  git add --all
  git commit --quiet -m "chore: create project from shipready $stack" || echo "warning: initial commit failed (see above); fix it and commit yourself" >&2
fi

step "done: $target"
step "next: docker compose up --build -d, then bash .shipready/scripts/preflight.sh"
