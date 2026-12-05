English | [Türkçe](README.tr.md)

# shipready

shipready is a reusable starting kit that makes a new software project production-quality from
its first commit, and gives it a score before delivery.

It exists because the expensive defects are rarely found by scanners. A typical list from a
reviewed take-home API: a write-capable API key hard-coded in the front-end bundle, plain-text
database passwords in app settings and compose files, no rate limiting, no HTTPS or HSTS, no
security headers, API docs open in every environment, identity based on static API keys, and no
record of who performed an operation. The answer here is secure-by-default templates, a test for
each control, and gates that cannot be skipped quietly.

## Two layers

| Layer | Where | What it is |
| --- | --- | --- |
| 1. core | `core/` | Language-agnostic: requirements, definition of done, spec and ADR templates, Claude Code settings and hooks, a security reviewer agent, git hooks, CI security workflow, preflight scoring. |
| 2. stack packs | `stacks/<name>/` | One per technology stack: a secure project template with a named test per requirement and a `shipready.json` that wires it into layer 1. See [stacks/README.md](stacks/README.md). |

Available stack packs:

| Pack | Stack | Docs |
| --- | --- | --- |
| `dotnet-react` | ASP.NET Core 10, EF Core, PostgreSQL 18, React 19 + TypeScript (Vite) | [stacks/dotnet-react/README.md](stacks/dotnet-react/README.md) |

## Create a new project in one command

```powershell
pwsh scripts/new-project.ps1 -Path D:\Projects\my-app            # PowerShell 7
```

```bash
bash scripts/new-project.sh ~/projects/my-app                     # bash / Git Bash
```

This copies the `dotnet-react` template (choose another pack with `-Stack` / `--stack`), adds
core (`.shipready/`, `.claude/`, `lefthook.yml`, CI workflows, Dependabot), restores packages,
generates local secrets that never enter git, runs `git init` and `lefthook install`, and makes
the first commit through the hooks. Then:

```bash
cd my-app
docker compose up --build -d
pwsh .shipready/scripts/preflight.ps1
```

## What is in core

| Path | Purpose |
| --- | --- |
| `core/requirements.md` | 26 yes/no requirements (SR-01 to SR-26) from OWASP ASVS 5.0.0 Level 2 plus production readiness items, each with a machine-readable Proof column. |
| `core/definition-of-done.md` | Checklist for every change and for delivery. |
| `core/SPEC.template.md`, `core/adr/0000-template.md` | Short spec and decision record templates. |
| `core/CLAUDE.template.md` | Project instructions for Claude Code: commands and non-negotiable rules. |
| `core/claude/settings.json` | Claude Code project settings: deny rules for `.env` and secret files, a PreToolUse hook that scans every `git commit` with gitleaks, a Stop hook that blocks finishing while build or tests fail. |
| `core/claude/hooks/` | The bash hook scripts used by the settings. |
| `core/claude/agents/security-reviewer.md` | Read-only subagent (Read, Grep, Glob) that reviews a project against the requirements with file:line evidence. |
| `core/lefthook.yml` | Git hooks: gitleaks on staged changes plus format and lint before commit, tests before push. |
| `core/ci/` | Reusable GitHub Actions security workflow, a caller template with the single required `ci-ok` job, and a Dependabot template. |
| `core/scripts/preflight.ps1`, `core/scripts/preflight.sh` | One command that scans a project and writes `preflight-report.md` with a status per requirement. |
| `core/shipready.example.json` | Example of the per-project config file. |

## Requirements on the machine

- git, bash (Git Bash on Windows), PowerShell 7 for `preflight.ps1`
- [gitleaks](https://github.com/gitleaks/gitleaks) and [lefthook](https://github.com/evilmartians/lefthook) on PATH
  (Windows: `winget install --id Gitleaks.Gitleaks -e` and `winget install --id evilmartians.lefthook -e`;
  open a new terminal afterwards, because winget changes PATH only for new shells)
- Docker, for Semgrep, Trivy and hadolint, which run as pinned images; nothing else is installed
- jq, Python or Node, so the bash scripts can read `shipready.json`

## Adopt core without a stack pack

Run from the new project's root, with this repository checked out at `$SHIPREADY`
(Git Bash on Windows):

```bash
mkdir -p .shipready .claude/hooks .claude/agents .github/workflows docs/adr
cp -r "$SHIPREADY/core/." .shipready/
cp "$SHIPREADY/core/claude/settings.json" .claude/settings.json
cp "$SHIPREADY/core/claude/hooks/"*.sh .claude/hooks/
cp "$SHIPREADY/core/claude/agents/security-reviewer.md" .claude/agents/
cp "$SHIPREADY/core/lefthook.yml" lefthook.yml
cp "$SHIPREADY/core/ci/shipready-security.yml" .github/workflows/shipready-security.yml
cp "$SHIPREADY/core/ci/ci.template.yml" .github/workflows/ci.yml
cp "$SHIPREADY/core/ci/dependabot.yml" .github/dependabot.yml
cp "$SHIPREADY/core/CLAUDE.template.md" CLAUDE.md
cp "$SHIPREADY/core/SPEC.template.md" SPEC.md
cp "$SHIPREADY/core/adr/0000-template.md" docs/adr/0000-template.md
cp "$SHIPREADY/core/shipready.example.json" shipready.json
lefthook install
```

Then:

1. Edit `shipready.json`: set `commands`, map each `test` requirement to a named test under
   `controls`, record `notApplicable` reasons and `manual` evidence.
2. Fill in `CLAUDE.md` and `SPEC.md`.
3. Add `preflight-report.md` to `.gitignore`, or commit it deliberately as delivery evidence.
4. In GitHub, make `ci-ok` the only required status check on the default branch.

With a stack pack, use `scripts/new-project.*` instead; the template already contains the tests
and a filled-in `shipready.json`.

### Sync later

Re-copy only the files a project should not customise: `.shipready/`, `.claude/hooks/`,
`.claude/agents/security-reviewer.md` and `.github/workflows/shipready-security.yml`. Review the
diff with `git diff` before committing. Merge changes to `.claude/settings.json`, `lefthook.yml`,
`ci.yml` and `dependabot.yml` by hand, because projects extend them.

## Run preflight

```powershell
pwsh .shipready/scripts/preflight.ps1                 # current directory
pwsh core/scripts/preflight.ps1 -Path D:\path\to\app  # from this repository
```

```bash
bash .shipready/scripts/preflight.sh
bash core/scripts/preflight.sh /path/to/app
```

Preflight runs gitleaks on the working tree and the whole git history, Semgrep CE (`p/default`),
Trivy fs (HIGH and CRITICAL vulnerabilities and misconfigurations), hadolint on every Dockerfile,
and the project's build, lint and test commands. It then writes `preflight-report.md` with a score
table and one row per requirement, with a status of **pass**, **fail**, **manual**,
**not-applicable** or **could not run**, plus evidence.

- Requirements that no tool can prove are reported as **manual**, never as pass.
- A tool that cannot run (for example Docker is not running) is reported as **could not run**,
  never as pass.
- Exit code: `0` no fail and nothing that could not run; `1` at least one fail; `2` no fail but
  something could not run.

The PowerShell and bash versions implement the same rules and produce the same report layout.

## What it proves and what it does not

Preflight and CI prove narrow things: the scanners found no known pattern, the project commands
pass, and a test with the mapped name exists in a green suite. They do **not** prove that
authorization is correct, that a business operation is atomic, that the audit record names the
right person, or that a test really checks its control. Scanners do not catch design flaws such as
a missing object-level authorization check. Those are covered by the named tests a stack pack
ships, the `security-reviewer` agent, and a human review of the `manual` rows. A clean report is a
floor, not a certificate.

## Pinned tool versions

| Tool | Version | Pin |
| --- | --- | --- |
| gitleaks (local) | 8.30.1 | winget `Gitleaks.Gitleaks` |
| lefthook (local) | 2.3.1 | winget `evilmartians.lefthook` |
| gitleaks (CI image) | v8.30.1 | `zricethezav/gitleaks@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f` |
| Semgrep CE | 1.188.0 | `semgrep/semgrep@sha256:6b9720fe4840fd9469f9189ce61a8cfa5ff6200c786e7ef5a822c3ec58f880c8` |
| Trivy | 0.69.3 | `aquasec/trivy@sha256:bcc376de8d77cfe086a917230e818dc9f8528e3c852f7b1aff648949b6258d1c` |
| hadolint | 2.15.1 | `hadolint/hadolint@sha256:32dac94127fd60b7b7e3fbfc65e1383b9b5e25c9bfd7b8536de7a539fe68a12d` |
| actions/checkout | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| aquasecurity/trivy-action | v0.35.0 | `57a97c7e7821a5776cebc9bb87c984fa69cba8f1` (installs Trivy v0.69.3) |

Trivy is held at 0.69.3 on purpose because of the March 2026 Trivy supply-chain incident. Review
the advisories before moving it. Image pins for preflight live in `core/scripts/images.env`; keep
them in sync with `core/ci/shipready-security.yml`.

## Add a stack pack

Create `stacks/<name>/` and follow the contract in [stacks/README.md](stacks/README.md): a secure
template, a named test per `test` requirement, a `shipready.json`, CI setup steps, Dependabot
entries and a README that maps each requirement ID to code and test.

## License

[MIT](LICENSE), Cahit Arslan.
