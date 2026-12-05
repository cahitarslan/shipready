#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Writes a GitHub template repository's contents: shipready core already adopted, optionally
    with a stack pack.

.DESCRIPTION
    Without -Stack: the technology-agnostic template (core adopted, placeholder shipready.json,
    README.md and README.tr.md that explain what to do after "Use this template").
    With -Stack <name>: that stack pack's template with core adopted, as new-project creates it,
    but without any per-project step.

    The output does NOT run secret setup, git init, lefthook install or a commit: those belong to
    the person who uses the template and run in .shipready/scripts/first-run.ps1 (or .sh).

    The output is deterministic: only files tracked in this shipready checkout are copied, and
    .shipready/VERSION records the source commit and the stack, never a timestamp. A dirty
    checkout is refused unless -AllowDirty (then VERSION says dirty=true).

    -Out must be empty or hold only a .git folder (a checkout of the template repository).
    -Force first deletes everything in -Out except .git, which is how a template repository is
    regenerated. Bash equivalent: scripts/export-template.sh.

.EXAMPLE
    pwsh scripts/export-template.ps1 -Out D:\Projects\shipready-template
    pwsh scripts/export-template.ps1 -Out D:\Projects\shipready-dotnet-react-template -Stack dotnet-react -Force
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Out,
    [string]$Stack = 'none',
    [switch]$Force,
    [switch]$AllowDirty
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) { Write-Host "[export-template] $Message" }

$shipready = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'lib/layout.ps1')

if ($Stack -ne 'none' -and -not (Test-Path -LiteralPath (Join-Path $shipready "stacks/$Stack/template"))) {
    throw "stack pack not found: stacks/$Stack (expected a template/ folder)"
}

$version = Get-ShipreadySourceVersion $shipready
if ($version.Dirty -eq 'true' -and -not $AllowDirty) {
    throw 'the shipready checkout has uncommitted or untracked changes; commit them first (or pass -AllowDirty for a trial export)'
}

$target = [IO.Path]::GetFullPath($Out)
$sep = [IO.Path]::DirectorySeparatorChar
if (($shipready.TrimEnd($sep) + $sep).StartsWith($target.TrimEnd($sep) + $sep, [StringComparison]::OrdinalIgnoreCase)) {
    throw "the output folder must not be the shipready checkout or one of its parents: $target"
}
New-Item -ItemType Directory -Force -Path $target | Out-Null
$existing = @(Get-ChildItem -LiteralPath $target -Force | Where-Object { $_.Name -ne '.git' })
if ($existing.Count -gt 0) {
    if (-not $Force) { throw "output folder is not empty (only a .git folder is allowed): $target; pass -Force to regenerate it" }
    Write-Step "removing the previous contents of $target (keeping .git)"
    $existing | Remove-Item -Recurse -Force
}

Write-Step "writing the $(if ($Stack -eq 'none') { 'technology-agnostic' } else { $Stack }) template to $target"
New-ShipreadyLayout -Root $shipready -Target $target -Stack $Stack -Template

$count = @(Get-ChildItem -LiteralPath $target -Recurse -File -Force | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' }).Count
Write-Step "done: $count files, source commit $($version.Commit) (dirty=$($version.Dirty)), stack $Stack"
Write-Step 'next: commit and push this folder to the template repository; users run .shipready/scripts/first-run after "Use this template"'
