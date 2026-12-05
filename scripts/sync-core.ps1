#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Brings a newer shipready core into an existing project.

.DESCRIPTION
    Replaces the core-owned files with the versions in this shipready checkout:
      .shipready/ (whole folder, including VERSION), .claude/hooks/*.sh,
      .claude/agents/security-reviewer.md, .github/workflows/shipready-security.yml
    Projects must not edit those files; anything changed there is overwritten.

    Never touches project-owned files. For the ones that started as a shipready copy
    (.claude/settings.json, lefthook.yml, .github/workflows/ci.yml, .github/dependabot.yml,
    docs/adr/0000-template.md) it lists those that differ from the new source, with the command
    to compare them, so the changes can be merged by hand.

    The project must be a git repository with a clean working tree (so "git diff" shows exactly
    what the sync changed); -Force skips that check. Nothing is committed.
    The stack is read from .shipready/VERSION; pass -Stack for a project made before VERSION
    existed. Bash equivalent: scripts/sync-core.sh.

.EXAMPLE
    pwsh scripts/sync-core.ps1 -Project D:\Projects\my-app
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Project,
    [string]$Stack = '',
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) { Write-Host "[sync-core] $Message" }

$shipready = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib/layout.ps1')

$target = (Resolve-Path -LiteralPath $Project).ProviderPath
if (-not (Test-Path -LiteralPath (Join-Path $target 'shipready.json'))) { throw "not a shipready project (no shipready.json): $target" }
if (-not $Force) {
    $status = (& git -C $target status --porcelain 2>$null) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "not a git repository: $target (pass -Force to sync anyway)" }
    if ($status) { throw "the project has uncommitted changes; commit or stash them first so the sync shows up alone in git diff (or pass -Force)" }
}

$old = Read-ShipreadyVersionFile (Join-Path $target '.shipready/VERSION')
if (-not $Stack) { $Stack = if ($old.Contains('stack')) { $old['stack'] } else { 'none' } }
$from = if ($old.Contains('commit')) { $old['commit'] } else { 'unknown (no .shipready/VERSION)' }

Install-ShipreadyCore -Root $shipready -Target $target -Stack $Stack
$new = Read-ShipreadyVersionFile (Join-Path $target '.shipready/VERSION')
Write-Step "core-owned files replaced: shipready $from -> $($new['commit']) (stack $Stack)"

$merge = Get-ShipreadyMergeFiles $shipready $Stack
$differs = @()
foreach ($dest in $merge.Keys) {
    $path = Join-Path $target $dest
    if (-not (Test-Path -LiteralPath $path)) { $differs += "  missing  $dest   (copy from $($merge[$dest]))"; continue }
    if ((Get-FileHash -LiteralPath $path).Hash -ne (Get-FileHash -LiteralPath $merge[$dest]).Hash) {
        $differs += "  differs  $dest   compare: git diff --no-index `"$($merge[$dest])`" `"$path`""
    }
}
if ($differs.Count -gt 0) {
    Write-Step 'project-owned files that differ from the new shipready source (merge by hand; differences you made on purpose are fine):'
    $differs | ForEach-Object { Write-Host $_ }
}
Write-Step 'review with "git status" and "git diff", run preflight, then commit'
