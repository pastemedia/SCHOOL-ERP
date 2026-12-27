# Omega School ERP

> Install once, start automatically, work on LAN without internet, and manage the school without requiring an IT administrator.

**Omega School ERP** is a Free & Open Source (Apache-2.0), local-first, server-authoritative School ERP designed for individual schools in India (initially Manipur). A single school-owned Windows PC runs the authoritative **.NET 10 LTS** modular monolith API, background worker, and dedicated loopback-only **PostgreSQL** instance. **Flutter** clients serve Windows desktops, Android, iOS, and optional browser portals.

## Architecture

```mermaid
flowchart TB
  WinApp["Windows Office Client (Flutter)"] --> LAN["Pinned LAN HTTPS + mDNS"]
  MobApp["Android / iOS App (Flutter)"] --> LAN
  Remote["Remote Users (Opt-in)"] --> Tunnel["Optional HTTPS Tunnel"]
  Tunnel --> Api["OmegaSchool.Api (.NET 10 Windows Service)"]
  LAN --> Api
  Mgr["Omega Server Manager"] --> Pipe["Restricted Named Pipe IPC"]
  Pipe --> Api
  Api --> Pg[("Dedicated PostgreSQL (127.0.0.1 Loopback)")]
  Api --> Files["Private Attachment Store"]
  Api --> Worker["OmegaSchool.Worker (Jobs, PDF, Backups)"]
  Worker --> Pdf["Sandboxed Chromium PDF Renderer"]
  Worker --> Backup[("External Encrypted Backup")]
```

## P0 MVP Modules

| ID | Module | Capabilities |
|---|---|---|
| `SCH` | School Config | School profile, board, academic year lifecycle/archive, grades, sections, subjects, roles, numbering sequences |
| `ADM` | Admissions | Enquiry-to-enrol workflow, checklists, duplicate check, CSV/XLSX staging preview & commit |
| `STU` | Student Register | Paginated search, separated PII/consent fields, dated section transfers, bulk promotion, withdrawal/TC |
| `GUA` | Family / Guardian | Multi-guardian links, access permissions, zero sibling leakage |
| `ATT` | Attendance | Class roster, Present/Absent/Late/Excused, idempotent batch save, offline drafts, audited corrections |
| `FEE` | Fees | Fee heads/plans, approval-gated concessions, deterministic invoice runs, partial allocations, atomic receipts, reversals, refunds |
| `ACC` | Finance Ledger | Double-entry chart of accounts, balanced immutable journals, mirror reversals, day-end cash/UPI/bank reconciliation, trial balance, fiscal period lock |
| `EXM` | Exams | Grading schemes (BSEM/COHSEM/CBSE/ICSE templates), marks entry (`Absent`/`Exempt` distinct from `0`), moderation, principal-published immutable revisions |
| `DOC` | Documents & Print | Private attachments, versioned Scriban HTML templates, offline Chromium PDF engine (A5/thermal receipts, A4 report cards, CR80 `85.60 x 53.98 mm` ID cards with opaque QR), multi-script Noto fonts |
| `MSG` | Notices | Audience targeting, expiry, acknowledgements, sanitized external outbox |
| `RPT` | Reports | Async PDF/XLSX/formula-safe CSV exports with audit logs and row limits |
| `SYNC` | Offline Sync | Scope-filtered incremental cursor changes, tombstones, deduplicated command queue with conflict detection |

## Repository Layout

- `server/` — `OmegaSchool.Domain`, `OmegaSchool.Application`, `OmegaSchool.Infrastructure`, `OmegaSchool.Api`, `OmegaSchool.Worker`, `OmegaSchool.Tests`
- `clients/omega_school_app/` — Adaptive Flutter desktop/mobile app (`en`, `hi`, `mni`, `mni_Mtei`)
- `packages/` — `api_contract/`, `generated_dart_client/`, `design_system/`, `report_templates/`
- `deployment/` — `installer/` (Inno Setup + `OmegaSchool.InstallerHelper`), `service_manager/`, `updater/`, `recovery/`
- `database/` — `migrations/`, `reference_data/`, `test_fixtures/` (synthetic Manipur demo data only)
- `docs/` — ADRs, threat model, backup/recovery runbook, release gate checklist, quick-start guide

## Developer Quickstart (Linux / macOS / Windows)

### Prerequisites
- .NET 10 SDK (`10.0.100+`)
- Flutter 3.50+ / Dart 3.14+
- Docker (for Testcontainers PostgreSQL integration tests)
- `postgresql-client` (`pg_dump` / `pg_restore` for backup/recovery tests)

### Build & Test Backend
```bash
dotnet restore OmegaSchool.sln
dotnet build OmegaSchool.sln -c Release --no-restore
dotnet test server/OmegaSchool.Tests -c Release --filter "Category=Unit"
dotnet test server/OmegaSchool.Tests -c Release --filter "Category=Integration"
```

### Build & Test Flutter Client
```bash
cd clients/omega_school_app
flutter pub get
flutter analyze
flutter test
flutter build web --release
```

### Windows Installer Build (Windows Host)
```powershell
./deployment/installer/scripts/fetch-offline-bundle.ps1
dotnet publish server/OmegaSchool.Api -c Release -r win-x64 --self-contained true -o deployment/installer/staged/api
dotnet publish deployment/installer/OmegaSchool.InstallerHelper -c Release -r win-x64 --self-contained true -o deployment/installer/staged/helper
dotnet publish deployment/service_manager/OmegaSchool.ServerManager -c Release -r win-x64 --self-contained true -o deployment/installer/staged/manager
iscc deployment/installer/OmegaSchoolERP.iss
```

## License

Licensed under the [Apache License, Version 2.0](LICENSE). Third-party software notices are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
