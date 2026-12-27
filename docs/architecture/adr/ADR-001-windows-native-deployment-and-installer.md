# ADR-001: Native Windows Deployment, Dedicated PostgreSQL & Inno Setup Installer

- **Status:** Accepted
- **Date:** 2026-12-27

## Context
Omega School ERP targets individual schools in India (initially Manipur) without dedicated IT staff. The primary server is a school-owned Windows 11 x64 PC running on a local LAN with intermittent or zero internet. Schools must install once, start automatically before login, and never run Docker Desktop, WSL, Kubernetes, or command-line database tools.

## Decision
1. Package the backend as a **self-contained .NET 10 LTS** (`win-x64`) Windows Service (`OmegaSchoolAPI`) using `Microsoft.Extensions.Hosting.WindowsServices`.
2. Ship an app-owned, isolated **PostgreSQL** instance (`OmegaSchoolDB`) bound strictly to `127.0.0.1` on an allocated port (`54832+`), authenticated with `scram-sha-256`, never touching any pre-existing PostgreSQL installation.
3. Build `OmegaSchoolERP_Setup.exe` with **Inno Setup** delegating transactional orchestration to `OmegaSchool.InstallerHelper` (.NET 10), which maintains a persistent JSON journal (`%ProgramData%\Omega\SchoolERP\staging\install-journal.json`) for idempotent resume and safe rollback.
4. Support two installer modes: **Set up this PC as school server** (default) and **Connect to existing school** (client-only, zero DB install).
5. Store immutable binaries under `%ProgramFiles%\Omega\SchoolERP\` and mutable school data under `%ProgramData%\Omega\SchoolERP\`. Uninstall retains encrypted school data by default.
6. Manage local lifecycle through `OmegaSchool.ServerManager` communicating over a restricted Windows Named Pipe (`OmegaSchool_Control_v1`), not an unauthenticated HTTP endpoint.
7. Stage large third-party binaries (`postgresql`, `chromium`, optional `restic`/`cloudflared`) via `deployment/installer/scripts/fetch-offline-bundle.ps1` with SHA-256 manifest verification rather than committing binaries to Git.

## Consequences
- Zero runtime cloud or container dependency; novice admins accept one UAC prompt and finish setup through a wizard.
- Cross-compilation (`dotnet publish -r win-x64`) is verified on Linux; native UAC, SCM reboot, NTFS ACLs, and Inno Setup execution run on `windows-latest` CI and clean Windows 11 VM release gates.
