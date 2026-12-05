#!/usr/bin/env bash
# Shared by new-project.sh, export-template.sh and sync-core.sh. Source it; do not run it.
# PowerShell twin: scripts/lib/layout.ps1 (see it for which files are core-owned and which
# are project-owned). Keep the two in step: same files, same places, same VERSION.

# Never copied, even when a checkout without git is used as the source: build output, installed
# packages, local secrets and preflight output.
SR_EXCLUDE_DIRS="bin obj node_modules dist secrets TestResults test-results playwright-report .vs"
SR_EXCLUDE_FILES=".env preflight-report.md"

sr_is_git() { git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; }

sr_excluded() {
  # true when relative path $1 has an excluded folder or file name
  local part name="${1##*/}"
  for part in $SR_EXCLUDE_FILES; do [ "$name" = "$part" ] && return 0; done
  local IFS=/
  for part in $1; do
    case " $SR_EXCLUDE_DIRS " in *" $part "*) return 0 ;; esac
  done
  return 1
}

# sr_source_files ROOT DIR: prints the relative paths of the files under ROOT/DIR, sorted. In a
# git checkout only tracked files count, so untracked leftovers never reach a project or template.
sr_source_files() {
  local root="$1" dir="${2%/}" rel
  [ -d "$root/$dir" ] || { echo "source folder not found: $root/$dir" >&2; return 1; }
  if sr_is_git "$root"; then
    git -C "$root" -c core.quotepath=off ls-files -z -- "$dir" | tr '\0' '\n' | sed -n "s#^$dir/##p"
  else
    (cd "$root/$dir" && find . -type f | sed 's#^\./##')
  fi | while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    sr_excluded "$rel" && continue
    [ -f "$root/$dir/$rel" ] && printf '%s\n' "$rel"
  done | LC_ALL=C sort
}

sr_copy_file() { mkdir -p "$(dirname "$2")" && cp "$1" "$2"; }

# sr_copy_tree ROOT DIR DEST
sr_copy_tree() {
  local root="$1" dir="$2" dest="$3" rel
  while IFS= read -r rel; do
    sr_copy_file "$root/$dir/$rel" "$dest/$rel"
  done < <(sr_source_files "$root" "$dir")
}

# sr_source_version ROOT: prints "commit dirty" of the shipready checkout.
sr_source_version() {
  local root="$1" commit dirty
  if ! sr_is_git "$root"; then echo "unknown unknown"; return; fi
  commit=$(git -C "$root" rev-parse HEAD 2>/dev/null) || commit=unknown
  if [ -n "$(git -C "$root" status --porcelain --untracked-files=normal)" ]; then dirty=true; else dirty=false; fi
  echo "$commit $dirty"
}

# sr_version_get FILE KEY: prints the value of KEY in a .shipready/VERSION file.
sr_version_get() { [ -f "$1" ] && sed -n "s/^$2=//p" "$1" | tr -d '\r' | head -n 1; }

# sr_install_core ROOT TARGET STACK: writes the core-owned files, replacing what was there.
sr_install_core() {
  local root="$1" target="$2" stack="$3" core="$1/core" rel guide commit dirty
  rm -rf "$target/.shipready"
  sr_copy_tree "$root" core "$target/.shipready"
  for guide in STACK-PACK-GUIDE.md STACK-PACK-GUIDE.tr.md; do
    sr_copy_file "$root/docs/$guide" "$target/.shipready/docs/$guide"
  done
  while IFS= read -r rel; do
    sr_copy_file "$core/claude/hooks/$rel" "$target/.claude/hooks/$rel"
  done < <(sr_source_files "$root" core/claude/hooks)
  sr_copy_file "$core/claude/agents/security-reviewer.md" "$target/.claude/agents/security-reviewer.md"
  sr_copy_file "$core/ci/shipready-security.yml" "$target/.github/workflows/shipready-security.yml"
  read -r commit dirty < <(sr_source_version "$root")
  printf '%s\n' \
    "# Written by shipready (new-project, export-template or sync-core). Do not edit." \
    "# Records which shipready commit the core-owned files came from." \
    "source=shipready" "commit=$commit" "dirty=$dirty" "stack=$stack" > "$target/.shipready/VERSION"
}

# sr_merge_files ROOT STACK: prints "project-path<TAB>source-path" for the project-owned files
# that start as a copy of a shipready source.
sr_merge_files() {
  local root="$1" stack="$2" core="$1/core" pack="$1/stacks/$2" ci dep
  ci="$core/ci/ci.template.yml"; dep="$core/ci/dependabot.yml"
  if [ -n "$stack" ] && [ "$stack" != none ]; then
    [ -f "$pack/ci/ci.yml" ] && ci="$pack/ci/ci.yml"
    [ -f "$pack/ci/dependabot.yml" ] && dep="$pack/ci/dependabot.yml"
  fi
  printf '%s\t%s\n' \
    .claude/settings.json "$core/claude/settings.json" \
    lefthook.yml "$core/lefthook.yml" \
    .github/workflows/ci.yml "$ci" \
    .github/dependabot.yml "$dep" \
    docs/adr/0000-template.md "$core/adr/0000-template.md"
}

# sr_new_layout ROOT TARGET STACK [template]: builds the adopted layout in TARGET (must exist).
# STACK "none" gives the technology-agnostic layout; "template" adds what a GitHub template
# repository needs.
sr_new_layout() {
  local root="$1" target="$2" stack="${3:-none}" template="${4:-}" core="$1/core" dest src
  if [ -n "$stack" ] && [ "$stack" != none ]; then
    [ -d "$root/stacks/$stack/template" ] || { echo "stack pack not found: stacks/$stack (expected a template/ folder)" >&2; return 1; }
    sr_copy_tree "$root" "stacks/$stack/template" "$target"
  else
    stack=none
    sr_copy_tree "$root" agnostic "$target"
    sr_copy_file "$core/CLAUDE.template.md" "$target/CLAUDE.md"
    sr_copy_file "$core/SPEC.template.md" "$target/SPEC.md"
    sr_copy_file "$core/shipready.example.json" "$target/shipready.json"
    sr_copy_file "$root/.editorconfig" "$target/.editorconfig"
    sr_copy_file "$root/.gitattributes" "$target/.gitattributes"
  fi
  sr_install_core "$root" "$target" "$stack"
  while IFS=$'\t' read -r dest src; do
    sr_copy_file "$src" "$target/$dest"
  done < <(sr_merge_files "$root" "$stack")
  if [ "$template" = template ]; then sr_copy_file "$root/LICENSE" "$target/LICENSE"; fi
}
