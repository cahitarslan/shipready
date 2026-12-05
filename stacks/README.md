# Stack packs

Layer 1 (`core/`) knows nothing about languages or frameworks. A stack pack is layer 2: it turns
the requirements in `core/requirements.md` into a working, secure-by-default project skeleton for
one technology stack, with a test per control.

The full contract, with the secure default and the test for every requirement, how each tool
calls the pack's commands and how to run the acceptance and sabotage checks, is the
[stack pack guide](../docs/STACK-PACK-GUIDE.md) ([Türkçe](../docs/STACK-PACK-GUIDE.tr.md)). This
page is the summary.

Packs:

- [`dotnet-react/`](dotnet-react/README.md): ASP.NET Core 10 + EF Core + PostgreSQL 18 API with a
  React + TypeScript SPA. Every `test` requirement has a named test; preflight passes on a
  generated project with only the manual rows left.

Create a project from a pack with `scripts/new-project.ps1 -Path <dir> [-Stack <name>]` or
`scripts/new-project.sh <dir> [--stack <name>]`, or export a GitHub template repository with
`scripts/export-template.ps1 -Out <dir> -Stack <name>`. Both expect `stacks/<name>/template/`
and, optionally, `stacks/<name>/ci/ci.yml` and `stacks/<name>/ci/dependabot.yml`, and copy only
files tracked by git. A template may provide `scripts/setup-secrets.ps1` and `.sh`;
`.shipready/scripts/first-run.*` runs them, together with `commands.install`.

## What a stack pack must provide

Put everything under `stacks/<name>/`.

1. **Project template** with the secure defaults already wired: authentication with individual
   identities, deny-by-default authorization, object-level checks, rate limiting, HTTPS and HSTS,
   security headers, API docs and debug output disabled outside development, generic error
   responses, audit records for state-changing operations, health and readiness endpoints,
   graceful shutdown, configuration that reads secrets from the environment or a secret store
   (committed config holds placeholders only).
2. **A named test for every requirement whose Proof column contains `test`.** The test must fail
   when the control is removed. Tests live in the template, so a new project starts with them.
3. **`shipready.json`** for the template:
   - `commands.build`, `commands.lint`, `commands.test` (and optionally `commands.format` and
     `commands.install`, which first-run uses).
     They run in bash (hooks, CI) and in PowerShell 7 (`preflight.ps1`), so use commands that
     work in both, such as `dotnet test` or `npm test`.
   - `controls`: one entry per `test` requirement: `{ "SR-07": { "test": "<TestName>", "file": "<path>" } }`.
     Preflight checks that the name appears in that file and that `commands.test` passed.
   - `notApplicable` only where the stack genuinely cannot have the feature, with a reason.
4. **CI setup steps** to paste into the `build-test` job of `core/ci/ci.template.yml` (toolchain
   setup and caches), with every action pinned to a commit SHA and least-privilege permissions.
   If the template has a Dockerfile, set the `dockerfile` input of the security workflow.
5. **Dependabot entries** for the stack's package ecosystems, added to `core/ci/dependabot.yml`.
6. **Dockerfile** (if the stack ships containers): pinned base image (tag plus digest), non-root
   `USER`, no secrets in build args or layers. It must pass hadolint and Trivy with no findings.
7. **A README** that maps each SR ID to the file that implements it and the test that proves it,
   and lists the stack-specific commands for `CLAUDE.md`.

## How a pack plugs into core

- **Preflight** reads `shipready.json` from the project root; no change to core is needed.
- **Hooks** (`lefthook.yml`, Claude Code Stop hook) read the same commands.
- **CI**: the project's `ci.yml` calls the core security workflow and runs the pack's
  `build-test` job; `ci-ok` aggregates both.
- **Extra Semgrep rules**: CI accepts a `semgrep-config` input. Preflight currently always uses
  the `p/default` registry ruleset; a pack that needs more rules must say so in its README.

## Acceptance for a new pack

A pack is done when a project generated from it, with no further changes:

- passes `preflight` with exit code 0, with only the `manual` rows left (SR-24 to SR-26), and
- fails `preflight` when any single control is removed (try at least SR-04, SR-07, SR-12, SR-13,
  SR-17), proving the tests are real. The guide's section 7 shows how to run this sabotage check.
