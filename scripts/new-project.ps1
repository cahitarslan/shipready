#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Creates a new project from shipready core plus a stack pack, in one command.

.DESCRIPTION
    1. Copies stacks/<Stack>/template to -Path (build output, node_modules and secrets excluded).
    2. Adds core: .shipready/ (all of core), .claude/ (settings, hooks, security reviewer agent),
       lefthook.yml, .github/workflows/shipready-security.yml, docs/adr/0000-template.md.
    3. Adds the pack's CI workflow (.github/workflows/ci.yml) and .github/dependabot.yml.
    4. Gives the project its own dotnet user-secrets ID.
    5. Restores tools and packages (skip with -SkipInstall).
    6. Runs the pack's secret setup script (random local secrets, never committed).
    7. git init, lefthook install, and an initial commit that goes through the hooks
       (skip the commit with -NoCommit).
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
$core = Join-Path $shipready 'core'
$pack = Join-Path $shipready "stacks/$Stack"
$template = Join-Path $pack 'template'
if (-not (Test-Path -LiteralPath $template)) { throw "stack pack not found: $pack (expected a template/ folder)" }

$target = [IO.Path]::GetFullPath($Path)
if ((Test-Path -LiteralPath $target) -and (Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1)) {
    throw "target exists and is not empty: $target"
}
New-Item -ItemType Directory -Force -Path $target | Out-Null

# 1. Template. Exclusions keep local build output and any local secret out of the new project.
Write-Step "copying stacks/$Stack/template -> $target"
$excludeDirs = @('bin', 'obj', 'node_modules', 'dist', 'secrets', 'TestResults', 'test-results', 'playwright-report', '.vs')
$excludeFiles = @('.env', 'preflight-report.md')
Get-ChildItem -LiteralPath $template -Recurse -Force -File | ForEach-Object {
    $relative = [IO.Path]::GetRelativePath($template, $_.FullName)
    $parts = $relative -split '[\\/]'
    if ($parts | Where-Object { $excludeDirs -contains $_ }) { return }
    if ($excludeFiles -contains $_.Name) { return }
    $destination = Join-Path $target $relative
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath $_.FullName -Destination $destination
}

# 2. Core.
Write-Step 'adding core: .shipready/, .claude/, lefthook.yml, workflows'
Copy-Item -LiteralPath $core -Destination (Join-Path $target '.shipready') -Recurse
foreach ($dir in '.claude/hooks', '.claude/agents', '.github/workflows', 'docs/adr') {
    New-Item -ItemType Directory -Force -Path (Join-Path $target $dir) | Out-Null
}
Copy-Item (Join-Path $core 'claude/settings.json') (Join-Path $target '.claude/settings.json')
Copy-Item (Join-Path $core 'claude/hooks/*.sh') (Join-Path $target '.claude/hooks')
Copy-Item (Join-Path $core 'claude/agents/security-reviewer.md') (Join-Path $target '.claude/agents')
Copy-Item (Join-Path $core 'lefthook.yml') (Join-Path $target 'lefthook.yml')
Copy-Item (Join-Path $core 'ci/shipready-security.yml') (Join-Path $target '.github/workflows/shipready-security.yml')
Copy-Item (Join-Path $core 'adr/0000-template.md') (Join-Path $target 'docs/adr/0000-template.md')

# 3. Pack CI (falls back to the core templates when a pack has none).
$packCi = Join-Path $pack 'ci/ci.yml'
Copy-Item $(if (Test-Path $packCi) { $packCi } else { Join-Path $core 'ci/ci.template.yml' }) (Join-Path $target '.github/workflows/ci.yml')
$packDependabot = Join-Path $pack 'ci/dependabot.yml'
Copy-Item $(if (Test-Path $packDependabot) { $packDependabot } else { Join-Path $core 'ci/dependabot.yml' }) (Join-Path $target '.github/dependabot.yml')

# 4. A user-secrets ID of its own, so two projects on one machine never share secrets.
Get-ChildItem -LiteralPath $target -Recurse -Filter '*.csproj' | ForEach-Object {
    $text = [IO.File]::ReadAllText($_.FullName)
    if ($text -match '<UserSecretsId>') {
        $text = $text -replace '<UserSecretsId>[^<]*</UserSecretsId>', "<UserSecretsId>$([guid]::NewGuid())</UserSecretsId>"
        [IO.File]::WriteAllText($_.FullName, $text, [Text.UTF8Encoding]::new($false))
    }
}

Push-Location -LiteralPath $target
try {
    # 5. Dependencies, restored into the project and the user's package caches only.
    if (-not $SkipInstall) {
        if (Test-Path '.config/dotnet-tools.json') { Write-Step 'dotnet tool restore'; dotnet tool restore | Out-Host }
        if (Get-ChildItem -Filter '*.slnx') { Write-Step 'dotnet restore'; dotnet restore | Out-Host }
        if (Test-Path 'web/package-lock.json') { Write-Step 'npm ci (web)'; npm ci --prefix web --no-audit --no-fund | Out-Host }
    }

    # 6. Local secrets.
    $setup = Join-Path $target 'scripts/setup-secrets.ps1'
    if (Test-Path -LiteralPath $setup) { Write-Step 'creating local secrets'; & $setup }

    # 7. Git and hooks.
    Write-Step 'git init and lefthook install'
    git init --quiet --initial-branch=main | Out-Host
    $lefthook = Get-Command lefthook -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
    if (-not $lefthook -and $env:LOCALAPPDATA) {
        $lefthook = Get-ChildItem (Join-Path $env:LOCALAPPDATA 'Microsoft/WinGet') -Filter 'lefthook.exe' -Recurse -Depth 3 -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
    }
    if ($lefthook) { & $lefthook install | Out-Host }
    else { Write-Warning 'lefthook not found: install it, then run "lefthook install" in the project' }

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
Write-Step 'next: docker compose up --build -d, then pwsh .shipready/scripts/preflight.ps1'
