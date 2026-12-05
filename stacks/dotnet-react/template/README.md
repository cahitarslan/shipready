# App

ASP.NET Core 10 API + React (Vite, TypeScript) SPA on PostgreSQL, generated from the shipready
`dotnet-react` stack pack. Commands, layout and rules are in [CLAUDE.md](CLAUDE.md); the domain
is described in [SPEC.md](SPEC.md); decisions are in [docs/adr](docs/adr).

## First run

```bash
pwsh scripts/setup-secrets.ps1        # or: bash scripts/setup-secrets.sh
docker compose up --build -d          # db, one-shot migrate, api (serves the SPA)
```

Open <https://localhost:8543> (self-signed certificate). `http://localhost:8090` redirects there.
If a port cannot be bound (Windows reserves ranges; see
`netsh interface ipv4 show excludedportrange protocol=tcp`), change it in `.env`.

## Develop

```bash
docker compose up -d db migrate       # database with the schema, as in production
dotnet run --project src/App.Api      # https://localhost:7443, Development: /docs and /openapi/v1.json
npm --prefix web run dev              # http://localhost:5173, proxies /api to the API
```

## Verify

```bash
dotnet test --solution App.slnx && npm --prefix web test   # needs Docker (Testcontainers)
pwsh .shipready/scripts/preflight.ps1                       # score against .shipready/requirements.md
```
