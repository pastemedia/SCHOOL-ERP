# Omega School ERP

[1.1.1 reliability review and upgrade notes](docs/operations/RELIABILITY_REVIEW.md)

[Version 1.1 pilot and signing guide](docs/operations/RELEASE_1_1.md)

[Five-phase pilot guide and audit](docs/operations/SCHOOL_WORKFLOWS_AUDIT.md) · [Device acceptance checklist](docs/operations/RELEASE_GATE_CHECKLIST.md)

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

## P1 Full ERP Modules

| Module | Capabilities |
|---|---|
| `Timetable` | Class/teacher/room slot scheduling with clash detection and substitution assignments |
| `Staff & HR` | Employee directory, department/designation management, leave requests & approval workflow |
| `Payroll` | Double-entry payroll runs (`DR 5000 / CR 2200 + 2210`), mirror reversals, A5 payslip PDFs |
| `Library` | Catalogue, copy availability guards, student/staff issue & return, exact decimal overdue fines |
| `Transport` | Route definitions, stops, vehicle seat-capacity enforcement, student assignments |
| `Inventory` | Item catalogue, immutable non-negative stock ledger, segregated purchase request approvals |
| `Hostel` | Buildings/rooms/bed-capacity allocations and vacate history |
| `LMS` | Assignments, submissions, score-validated grading |
| `Smartboards` | Teacher, principal and school admin whiteboard with blank or grid pages, lesson presentation and per-page PNG export. Mirror the device using the OS. Pages are temporary and do not sync. |
| `Events` | School calendar events and holiday CSV import |

## Security, Testing & Operations

- **Operations & Security Console**: In-app 3-tab Server Manager (`Health & Pairing`, `Security & Audit` with TOTP MFA enrollment/verification & tamper-evident hash-chain verification, and `Encrypted Backups` creating AES-256-GCM `.obkp` bundles).
- **Automated Test Suites**:
  - `server/OmegaSchool.Tests/`: Domain & deployment CLI unit tests, full-stack PostgreSQL integration suite, P1 ERP suite, OWASP security hardening suite (`SecurityHardeningIntegrationTests`), and multi-script Indic/Meitei Mayek golden PDF suite (`MultiScriptPdfTests`).
  - `tests/security/`: [OWASP API Top 10 checklist](tests/security/owasp-baseline-checklist.md) and authorized ZAP OpenAPI scan wrapper (`zap-api-scan.sh`).
  - `tests/performance/`: 50-VU k6 LAN load & soak tests (`k6-lan-load.js`, `k6-soak.js`).
  - `tests/installer/` & `tests/recovery/`: Windows 11 VM acceptance verifier (`windows-vm-acceptance.ps1`) and clean PostgreSQL restore drill (`restore-drill.ps1`).
- **Supply Chain & Release Pipeline**:
  - Every push to `main` enforces a transitive NuGet vulnerability audit gate and uploads a CycloneDX 1.7 JSON SBOM (`omega-school-erp-sbom`).
  - Pushing a `v*.*.*` tag (or dispatching `release.yml`) builds Linux API, Windows `OmegaSchoolERP_Setup.exe`, Flutter Web, Android APK, CycloneDX SBOM, and unified `SHA256SUMS.txt` into a GitHub Release.
- **Manual Release Gates**: Tracked in [docs/operations/RELEASE_GATE_CHECKLIST.md](docs/operations/RELEASE_GATE_CHECKLIST.md).

## Repository Layout

- `server/` — `OmegaSchool.Domain`, `OmegaSchool.Application`, `OmegaSchool.Infrastructure`, `OmegaSchool.Api`, `OmegaSchool.Worker`, `OmegaSchool.Tests`
- `clients/omega_school_app/` — Adaptive Flutter desktop/mobile app (`en`, `hi`, `mni`, `mni_Mtei`)
- `packages/` — `api_contract/`, `generated_dart_client/`, `design_system/`, `report_templates/`
- `deployment/` — `installer/` (Inno Setup + `OmegaSchool.InstallerHelper`), `service_manager/`, `updater/`, `recovery/`
- `database/` — `migrations/` (`0001_initial_create.sql`, `0002_p1_full_erp.sql`), `reference_data/`, `test_fixtures/` (synthetic Manipur demo data only)
- `tests/` — `security/`, `performance/`, `installer/`, `recovery/`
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
flutter analyze --no-fatal-infos
flutter test
flutter build web --release --no-web-resources-cdn
```

### Windows installer build

Use the [Windows packaging workflow](.github/workflows/ci-windows.yml) for the full staging sequence. It builds the Flutter desktop client, API, background worker and management tools, stages offline dependencies, checks service setup and reinstall, then packages the installer with its SHA-256 manifest. To build the pilot branch with GitHub CLI, run

```sh
gh workflow run ci-windows.yml --ref feature/school-workflows
```

## License

Licensed under the [Apache License, Version 2.0](LICENSE). Third-party software notices are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
