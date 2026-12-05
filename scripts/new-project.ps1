#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Creates a new project from shipready core plus a stack pack, in one command.

.DESCRIPTION
    1. Builds the adopted layout in -Path (scripts/lib/layout.ps1, shared with export-template):
       the pack's template (tracked files only), core in .shipready/ (with VERSION), .claude/
       (settings, hooks, security reviewer agent), lefthook.yml, the security workflow, the pack's
       CI workflow and Dependabot config, docs/adr/0000-template.md.
    2. git init.
    3. .shipready/scripts/first-run.ps1: commands.install (skip with -SkipInstall), the pack's
       secret setup (random local secrets, never committed; a dotnet-react project also gets its
       own UserSecretsId there), lefthook install.
    4. An initial commit that goes through the hooks (skip with -NoCommit).
    Bash equivalent: scripts/new-project.sh.

.EXAMPLE
    pwsh scripts/new-project.ps1 -Path D:\Projects\my-app
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Path,
    [string]$Stack = 'dotnet-react',
    [switch]$SkipInstall,
    [switch]$NoCommit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true

function Write-Step([string]$Message) { Write-Host "[new-project] $Message" }

$shipready = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib/layout.ps1')
if (-not (Test-Path -LiteralPath (Join-Path $shipready "stacks/$Stack/template"))) {
    throw "stack pack not found: stacks/$Stack (expected a template/ folder)"
}

$target = [IO.Path]::GetFullPath($Path)
if ((Test-Path -LiteralPath $target) -and (Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1)) {
    throw "target exists and is not empty: $target"
}
New-Item -ItemType Directory -Force -Path $target | Out-Null

# 1. Layout.
Write-Step "copying stacks/$Stack/template and core -> $target"
New-ShipreadyLayout -Root $shipready -Target $target -Stack $Stack

Push-Location -LiteralPath $target
try {
    # 2. Git.
    Write-Step 'git init'
    git init --quiet --initial-branch=main | Out-Host

    # 3. Dependencies, local secrets, hooks.
    & (Join-Path $target '.shipready/scripts/first-run.ps1') -SkipInstall:$SkipInstall

    # 4. First commit.
    if (-not $NoCommit) {
        Write-Step 'initial commit (runs the pre-commit hooks)'
        git add --all
        $PSNativeCommandUseErrorActionPreference = $false
        git commit --quiet -m "chore: create project from shipready $Stack" | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Warning 'initial commit failed (see above); fix it and commit yourself' }
    }
} finally {
    Pop-Location
}

Write-Step "done: $target"
