# Stack pack: dotnet-react

ASP.NET Core 10 API (EF Core 10, PostgreSQL 18) with a React 19 + TypeScript SPA (Vite 8) served
from the same origin. Every `test` requirement in `core/requirements.md` has a named test that
fails when the control is removed; the mapping is in `template/shipready.json`.

## Create a project

```powershell
pwsh scripts/new-project.ps1 -Path D:\Projects\my-app     # from the shipready checkout
```

```bash
bash scripts/new-project.sh ~/projects/my-app
```

The script copies `template/` (files tracked by git), adds core (`.shipready/`, `.claude/`,
`lefthook.yml`, the security workflow), this pack's `ci/ci.yml` and `ci/dependabot.yml`, runs
`git init` and `.shipready/scripts/first-run.*`, and makes the first commit through the hooks.
first-run restores packages (`commands.install`) and runs `scripts/setup-secrets.*`, which gives
the API its own user-secrets ID (replacing the template's all-zero one) and writes random local
secrets to `~/.shipready-secrets/<UserSecretsId>/` (outside the project, recorded in `.env` as
`SECRETS_DIR`) and the runtime database password to dotnet user-secrets; then it runs
`lefthook install`.

For a GitHub template repository with this pack, use
`pwsh scripts/export-template.ps1 -Out <dir> -Stack dotnet-react`; whoever uses the template runs
`.shipready/scripts/first-run.*` once per machine. Options: `-SkipInstall`,
`-NoCommit` (`--skip-install`, `--no-commit` in bash). It is not packaged as a `dotnet new`
template: a script already does the job in one command and also wires core and git, which a
`dotnet new` template cannot.

Then: `docker compose up --build -d` and `pwsh .shipready/scripts/preflight.ps1`.

Needs: .NET SDK 10.0.404 or a later 10.0 feature band (`global.json`), Node 22.12+ (24 LTS in CI
and the image), Docker (Testcontainers, compose, preflight scanners), gitleaks and lefthook.

## What is in the template

| Path | What |
| --- | --- |
| `src/App.Domain` | Entities (`Account`, `Transfer`, `AuditEntry`) and `MoneyRules`; no dependencies. |
| `src/App.Application` | `AccountService` use cases and ports (`IAccountRepository`, `IUnitOfWork`, `IAuditTrail`). |
| `src/App.Infrastructure` | EF Core `AppDbContext` (Identity, data protection keys), repositories, audit trail, `AuditGuardInterceptor`, migrations. |
| `src/App.Api` | Minimal API endpoints, cookie auth, antiforgery, rate limiting, security headers, health, OpenTelemetry, `migrate` command. |
| `tests/App.Tests` | xUnit v3 + WebApplicationFactory + Testcontainers PostgreSQL; one test per control. |
| `web/` | Vite + React + TypeScript (strict), ESLint, Vitest, Playwright smoke test. |
| `db/init/01-roles.sh` | Creates `app_owner` (migrations) and `app_runtime` (the app). |
| `compose.yaml`, `Dockerfile` | db + one-shot `migrate` + api; Compose secrets; chiseled non-root image, pinned digests. |
| `scripts/setup-secrets.*` | Generates local secrets and the self-signed HTTPS certificate. |
| `docs/adr/` | 0001 404 for other users' resources, 0002 cookie session, 0003 migrations and DB roles. |

## Requirement map

Test file paths are relative to the generated project. "Implemented in" names the main place.

| ID | Implemented in | Test (file :: name) |
| --- | --- | --- |
| SR-01 | `setup-secrets.*` writes secrets outside the working tree; `.gitignore` (`.env`, `secrets/`, `*.pfx`); lefthook + CI gitleaks | gitleaks (core) |
| SR-02 | `DatabaseOptions` (`[Required] Password`, `ValidateOnStart`), `ContainerSecrets` (`/run/secrets`), user-secrets | `Configuration/SecretConfigurationTests.cs` :: `App_refuses_to_start_without_the_database_password_secret` (also `Committed_config_files_hold_no_password_or_connection_string_credential`) |
| SR-03 | Same-origin cookie session, `web/src/api.ts` (no key, no token) | `web/src/security/bundle.test.ts` :: `SR03_built_bundle_contains_no_credentials` |
| SR-04 | Fallback policy "authenticated user" in `ApiServices`, cookie events answer 401 | `Security/AuthenticationTests.cs` :: `Every_protected_endpoint_returns_401_without_credentials_or_with_a_static_key` |
| SR-05 | `__Host-` HttpOnly Secure SameSite=Strict cookie, data protection, 8 h expiry | `Security/AuthenticationTests.cs` :: `Tampered_foreign_purpose_and_expired_session_cookies_are_rejected` |
| SR-06 | `admin` policy (role `Admin`) on `/api/admin/audit` | `Security/AuthorizationTests.cs` :: `User_without_admin_role_gets_403_on_admin_endpoint` |
| SR-07 | Owner filter in `FindOwnedAsync` / `LockOwnedAsync`, 404 (ADR 0001) | `Security/AuthorizationTests.cs` :: `User_cannot_read_or_change_another_users_account` |
| SR-08 | `MoneyRules`, `AccountService` validation, JSON binding errors to 400 | `Accounts/ValidationTests.cs` :: `Invalid_input_is_rejected_with_400` |
| SR-09 | EF Core LINQ and `FromSql` (parameterized) only | Semgrep (core) |
| SR-10 | `UnitOfWork.ExecuteInTransactionAsync`: one transaction, one SaveChanges | `Accounts/TransferTests.cs` :: `Failure_injected_mid_transfer_leaves_every_balance_unchanged` |
| SR-11 | `SELECT ... FOR UPDATE` in id order, unique (owner, idempotency key), key checked under the lock | `Accounts/TransferTests.cs` :: `Parallel_transfers_never_overdraw_the_balance` (also `Replayed_transfer_with_same_idempotency_key_is_applied_once`) |
| SR-12 | `RateLimitPolicies`: global limiter per user ID (per IP when anonymous), stricter `auth` policy on login/register, 429 + Retry-After | `Security/RateLimitTests.cs` :: `Exceeding_the_per_user_limit_returns_429_with_retry_after` (also `Exceeding_the_login_limit_returns_429`) |
| SR-13 | `UseHsts` (365 days, includeSubDomains) outside Development, `UseHttpsRedirection` (308) | `Security/TransportAndHeaderTests.cs` :: `Http_is_redirected_and_https_responses_send_hsts` |
| SR-14 | `SecurityHeaderPolicies` (NetEscapades): CSP with `frame-ancestors 'none'`, nosniff, Referrer-Policy, X-Frame-Options | `Security/TransportAndHeaderTests.cs` :: `Responses_carry_security_headers` |
| SR-15 | `MapOpenApi` and Scalar (`/docs`) only when `IsDevelopment()` | `Security/TransportAndHeaderTests.cs` :: `Api_docs_return_404_in_production` |
| SR-16 | `AddProblemDetails`, `UseExceptionHandler`, `UseStatusCodePages` | `Security/ErrorAndLoggingTests.cs` :: `Unexpected_error_returns_generic_problem_with_trace_id_only` |
| SR-17 | `AuditTrail` adds the row to the same SaveChanges; `AuditGuardInterceptor`; grants + trigger make it append-only; registration (same transaction as the user row) and each successful sign-in are audited too | `Auditing/AuditTests.cs` :: `Operation_writes_audit_record_with_acting_user` (also `Runtime_database_role_cannot_change_or_delete_audit_rows`, `Registration_and_sign_in_write_audit_records`) |
| SR-18 | `RequestLoggingMiddleware` (no headers, query or body), `LogSanitizer`, JSON console logs | `Security/ErrorAndLoggingTests.cs` :: `Logs_hold_no_credentials_and_neutralize_line_breaks` |
| SR-19 | Identity password hashing (PBKDF2); no MD5/SHA-1 | Semgrep (core) |
| SR-20 | Lock files (`packages.lock.json`, `package-lock.json`), NuGetAudit (moderate+ fails restore) | Trivy (core) |
| SR-21 | `Dockerfile`: pinned digests, chiseled image, `USER 1654` | hadolint + Trivy (core) |
| SR-22 | `shipready.json` commands | build, lint, test commands |
| SR-23 | `/health/live` (no checks), `/health/ready` (database) | `HealthTests.cs` :: `Readiness_reflects_database_availability` |
| SR-24 | `Shutdown:TimeoutSeconds` 30 s, compose `stop_grace_period` 40 s | manual |
| SR-25, SR-26 | Not in the template | manual |

Extra controls without an SR row: `State_changing_request_without_antiforgery_token_is_rejected`
(CSRF), `Registering_an_existing_email_answers_like_a_new_registration` (no account enumeration:
register answers 204 whether or not the e-mail exists; a weak password is reported the same way
for both), `Runtime_database_role_cannot_run_ddl` (least privilege, ADR 0003), `ArchitectureTests`
(layering).

Failed sign-ins and refused registrations are not audit rows: an audit row needs an authenticated
actor (`AuditEntry` refuses an empty user ID), and for an unknown e-mail there is none. Recording
them would need a separate security-event table or a nullable actor; that is not done.

## Decisions worth knowing

- **Secrets.** No file in the repository holds a credential. The connection string is assembled
  from `Database:*` settings at runtime; only `Database:Password` is secret and comes from
  user-secrets (development), the environment, or `/run/secrets/Database__Password` (Compose
  secrets, any orchestrator that mounts secret files). The setup script writes secret files to
  `~/.shipready-secrets/<UserSecretsId>/`, outside the working tree: an in-tree `secrets/` folder,
  even git-ignored, is found by the gitleaks working-tree scan (it flags the `.pfx` by name) and
  by any careless `git add -f`.
- **Two database roles.** See ADR 0003. New tables need grants in the migration that creates them,
  or the runtime role cannot use them and the tests fail.
- **HTTPS in compose.** The container serves HTTPS itself with a self-signed localhost certificate
  from `SECRETS_DIR/https.pfx`, and HTTP redirects to it. Behind a TLS-terminating proxy, set
  `ASPNETCORE_FORWARDEDHEADERS_ENABLED=true`.
- **Docs in Development only.** `/docs` (Scalar) gets a relaxed header policy without CSP, which is
  selected only when the environment is Development.
- **Tests run in the Production environment** by default, so they see what ships.
- **Analyzers.** `AnalysisLevel` `latest-all` with warnings as errors. Turned off, each with a reason
  in `.editorconfig`: CA1515, CA2007, CA1062, CA1303 everywhere; CA1707, CA2234, CA2100 in tests.

## Known issue: slow Playwright exit on Windows

`npm --prefix web run test:e2e` can take minutes on Windows although the test itself takes a
second. Measured on Windows 11 with Chrome (channel `chrome`) and Playwright 1.65.2: Chrome starts
in about 0.5 s and the test ends normally, but Chrome's sandboxed network service creates
`Default/Cache/No_Vary_Search`, `Default/Cache/Cache_Data` and `Default/Shared Dictionary/cache`
in the temporary profile with an ACL that grants access only to its AppContainer SID. The user
cannot delete them, so Playwright's temporary-directory cleanup in `browser.close()` keeps
retrying and the worker hangs until its own timeout. The folders stay behind in
`%TEMP%\playwright_chromiumdev_profile-*` (removing them needs `takeown` and `icacls`). Ruled
out: `webServer` (none configured), browser launch time, the reporter. Not fixed: passing
`--disable-features=NetworkServiceSandbox` did not change the ACLs; the bundled Playwright
Chromium was not tried because it needs a browser download. The smoke test is not part of
`commands.test` or CI, so hooks, preflight and CI are not slowed by it; Linux was not tried.

## Commands for CLAUDE.md

The template's `CLAUDE.md` is already filled in. `shipready.json`:

| Command | Value |
| --- | --- |
| build | `dotnet build App.slnx && npm --prefix web run build` |
| lint | `dotnet format App.slnx --verify-no-changes && npm --prefix web run lint` |
| test | `dotnet test --solution App.slnx && npm --prefix web test` (needs Docker) |

## CI and Dependabot

`ci/ci.yml` is `core/ci/ci.template.yml` with the toolchain steps (all pinned by commit SHA:
`actions/setup-dotnet` v6.1.0 `0f4a354d...`, `actions/setup-node` v7.2.0 `8fccf151...`,
`actions/cache` v6.1.0 `55cc8345...`), a locked restore, `dockerfile: "Dockerfile"` for the Trivy
image scan, and `dotnet ef migrations has-pending-model-changes`. `ci/dependabot.yml` adds
`nuget`, `npm` (`/web`) and `docker-compose` to the core entries.

## Versions

| Component | Version |
| --- | --- |
| .NET SDK / ASP.NET Core / EF Core | 10.0.404 / 10.0.15 / 10.0.15 |
| Npgsql EF Core provider | 10.0.4 |
| NetEscapades.AspNetCore.SecurityHeaders | 1.3.1 |
| Scalar.AspNetCore | 3.4.3 |
| OpenTelemetry (.NET) | 1.21.0 |
| xUnit v3 / Testcontainers.PostgreSql | 4.0.4 / 4.17.0 (Microsoft.Testing.Platform runner) |
| React / Vite / TypeScript | 19.3.1 / 8.4.1 / 6.0.3 (typescript-eslint does not support 7.x yet) |
| ESLint / Vitest / Playwright | 10.16.0 / 5.1.2 / 1.65.2 |
| Images | `node:24.23.0-alpine3.24`, `dotnet/sdk:10.0.404-noble`, `dotnet/aspnet:10.0.15-noble-chiseled`, `postgres:18.7-alpine3.24`, all with digests |
