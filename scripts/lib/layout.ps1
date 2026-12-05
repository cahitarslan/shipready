# Shared by new-project.ps1, export-template.ps1 and sync-core.ps1. Dot-source it; do not run it.
# Bash twin: scripts/lib/layout.sh. Keep the two in step: same files, same places, same VERSION.
#
# Layout of a project (or template repository) that adopted shipready:
#   core-owned, replaced by sync-core:  .shipready/ (all of core + docs/STACK-PACK-GUIDE*.md under
#                                        .shipready/docs/ + VERSION), .claude/hooks/*.sh,
#                                        .claude/agents/security-reviewer.md,
#                                        .github/workflows/shipready-security.yml
#   project-owned after creation:       .claude/settings.json, lefthook.yml, .github/workflows/ci.yml,
#                                        .github/dependabot.yml, CLAUDE.md, SPEC.md, shipready.json,
#                                        docs/adr/, README*, .gitignore, and the stack's own files

Set-StrictMode -Version Latest

# Never copied, even when a checkout without git is used as the source: build output, installed
# packages, local secrets and preflight output.
$script:ShipreadyExcludeDirs = @('bin', 'obj', 'node_modules', 'dist', 'secrets', 'TestResults', 'test-results', 'playwright-report', '.vs')
$script:ShipreadyExcludeFiles = @('.env', 'preflight-report.md')

function Test-ShipreadyGit([string]$Root) {
    $null = & git -C $Root rev-parse --is-inside-work-tree 2>$null
    return $LASTEXITCODE -eq 0
}

function Get-ShipreadySourceFiles {
    # Relative paths (forward slashes, sorted) of the files under $Root/$Dir. In a git checkout only
    # tracked files count, so untracked leftovers never reach a project or a template.
    param([string]$Root, [string]$Dir)
    $base = Join-Path $Root $Dir
    if (-not (Test-Path -LiteralPath $base)) { throw "source folder not found: $base" }
    $files = if (Test-ShipreadyGit $Root) {
        $prefix = ($Dir.TrimEnd('/') + '/')
        $raw = (& git -C $Root -c core.quotepath=off ls-files -z -- $Dir) -join ''
        $raw.Split([char]0, [StringSplitOptions]::RemoveEmptyEntries) |
            Where-Object { $_.StartsWith($prefix) } | ForEach-Object { $_.Substring($prefix.Length) }
    } else {
        Get-ChildItem -LiteralPath $base -Recurse -Force -File |
            ForEach-Object { [IO.Path]::GetRelativePath($base, $_.FullName) -replace '\\', '/' }
    }
    $files | Where-Object {
        $parts = $_ -split '/'
        -not ($parts | Where-Object { $script:ShipreadyExcludeDirs -contains $_ }) -and
        -not ($script:ShipreadyExcludeFiles -contains $parts[-1]) -and
        (Test-Path -LiteralPath (Join-Path $base $_) -PathType Leaf)
    } | Sort-Object -CaseSensitive
}

function Copy-ShipreadyTree {
    # Copies the source files of $Root/$Dir into $Destination, keeping relative paths.
    param([string]$Root, [string]$Dir, [string]$Destination)
    foreach ($rel in Get-ShipreadySourceFiles $Root $Dir) {
        Copy-ShipreadyFile (Join-Path (Join-Path $Root $Dir) $rel) (Join-Path $Destination $rel)
    }
}

function Copy-ShipreadyFile([string]$Source, [string]$Destination) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
}

function Get-ShipreadySourceVersion([string]$Root) {
    # Commit of the shipready checkout and whether it has uncommitted or untracked changes.
    if (-not (Test-ShipreadyGit $Root)) { return @{ Commit = 'unknown'; Dirty = 'unknown' } }
    $commit = (& git -C $Root rev-parse HEAD 2>$null)
    if ($LASTEXITCODE -ne 0) { $commit = 'unknown' }
    $status = (& git -C $Root status --porcelain --untracked-files=normal) -join "`n"
    return @{ Commit = $commit; Dirty = $(if ($status) { 'true' } else { 'false' }) }
}

function Read-ShipreadyVersionFile([string]$Path) {
    # Parses a .shipready/VERSION file (key=value lines) into a hashtable.
    $map = @{}
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in Get-Content -LiteralPath $Path) {
            if ($line -match '^([a-z-]+)=(.*)$') { $map[$Matches[1]] = $Matches[2].Trim() }
        }
    }
    return $map
}

function Install-ShipreadyCore {
    # Writes the core-owned files into $Target, replacing what was there. Used on creation, on
    # export and by sync-core. $Stack is recorded in .shipready/VERSION ('none' for no stack).
    param([string]$Root, [string]$Target, [string]$Stack)
    $core = Join-Path $Root 'core'
    $dotShipready = Join-Path $Target '.shipready'
    if (Test-Path -LiteralPath $dotShipready) { Remove-Item -LiteralPath $dotShipready -Recurse -Force }
    Copy-ShipreadyTree $Root 'core' $dotShipready
    foreach ($guide in 'STACK-PACK-GUIDE.md', 'STACK-PACK-GUIDE.tr.md') {
        Copy-ShipreadyFile (Join-Path $Root "docs/$guide") (Join-Path $dotShipready "docs/$guide")
    }

    $hooks = Join-Path $Target '.claude/hooks'
    foreach ($rel in Get-ShipreadySourceFiles $Root 'core/claude/hooks') {
        Copy-ShipreadyFile (Join-Path $core "claude/hooks/$rel") (Join-Path $hooks $rel)
    }
    Copy-ShipreadyFile (Join-Path $core 'claude/agents/security-reviewer.md') (Join-Path $Target '.claude/agents/security-reviewer.md')
    Copy-ShipreadyFile (Join-Path $core 'ci/shipready-security.yml') (Join-Path $Target '.github/workflows/shipready-security.yml')

    $version = Get-ShipreadySourceVersion $Root
    $text = "# Written by shipready (new-project, export-template or sync-core). Do not edit.`n" +
        "# Records which shipready commit the core-owned files came from.`n" +
        "source=shipready`ncommit=$($version.Commit)`ndirty=$($version.Dirty)`nstack=$Stack`n"
    [IO.File]::WriteAllText((Join-Path $dotShipready 'VERSION'), $text, [Text.UTF8Encoding]::new($false))
}

function Get-ShipreadyMergeFiles([string]$Root, [string]$Stack) {
    # Project-owned files that start as a copy of a shipready source: @{ project path = source path }.
    $core = Join-Path $Root 'core'
    $pack = Join-Path $Root "stacks/$Stack"
    $packCi = Join-Path $pack 'ci/ci.yml'
    $packDependabot = Join-Path $pack 'ci/dependabot.yml'
    $hasPack = $Stack -and $Stack -ne 'none'
    return [ordered]@{
        '.claude/settings.json'     = Join-Path $core 'claude/settings.json'
        'lefthook.yml'              = Join-Path $core 'lefthook.yml'
        '.github/workflows/ci.yml'  = $(if ($hasPack -and (Test-Path $packCi)) { $packCi } else { Join-Path $core 'ci/ci.template.yml' })
        '.github/dependabot.yml'    = $(if ($hasPack -and (Test-Path $packDependabot)) { $packDependabot } else { Join-Path $core 'ci/dependabot.yml' })
        'docs/adr/0000-template.md' = Join-Path $core 'adr/0000-template.md'
    }
}

function New-ShipreadyLayout {
    # Builds the adopted project layout in $Target (which must exist). $Stack 'none' gives the
    # technology-agnostic layout. -Template adds the files a GitHub template repository needs.
    param([string]$Root, [string]$Target, [string]$Stack = 'none', [switch]$Template)
    $core = Join-Path $Root 'core'
    if ($Stack -and $Stack -ne 'none') {
        if (-not (Test-Path -LiteralPath (Join-Path $Root "stacks/$Stack/template"))) {
            throw "stack pack not found: stacks/$Stack (expected a template/ folder)"
        }
        Copy-ShipreadyTree $Root "stacks/$Stack/template" $Target
    } else {
        $Stack = 'none'
        Copy-ShipreadyTree $Root 'agnostic' $Target
        Copy-ShipreadyFile (Join-Path $core 'CLAUDE.template.md') (Join-Path $Target 'CLAUDE.md')
        Copy-ShipreadyFile (Join-Path $core 'SPEC.template.md') (Join-Path $Target 'SPEC.md')
        Copy-ShipreadyFile (Join-Path $core 'shipready.example.json') (Join-Path $Target 'shipready.json')
        Copy-ShipreadyFile (Join-Path $Root '.editorconfig') (Join-Path $Target '.editorconfig')
        Copy-ShipreadyFile (Join-Path $Root '.gitattributes') (Join-Path $Target '.gitattributes')
    }
    Install-ShipreadyCore $Root $Target $Stack
    $merge = Get-ShipreadyMergeFiles $Root $Stack
    foreach ($dest in $merge.Keys) { Copy-ShipreadyFile $merge[$dest] (Join-Path $Target $dest) }
    if ($Template) { Copy-ShipreadyFile (Join-Path $Root 'LICENSE') (Join-Path $Target 'LICENSE') }
}
