# Changelog

All notable changes to **Omega School ERP** are documented in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-27

### Added
- **Architecture & Foundation**: `.NET 10 LTS` modular monolith (`Domain`, `Application`, `Infrastructure`, `Api`, `Worker`) with zero ASP.NET/EF dependencies in `OmegaSchool.Domain`, Central Package Management (`Directory.Packages.props`), Apache-2.0 license, ADRs, threat model, and backup/recovery runbook.
- **P0 MVP Modules (`SCH`, `ADM`, `STU`, `GUA`, `ATT`, `FEE`, `ACC`, `EXM`, `DOC`, `MSG`, `RPT`, `SYNC`)**:
  - 11 PostgreSQL schemas (`database/migrations/0001_initial_create.sql`), `numeric(18,2)` money storage, balanced immutable double-entry journals & mirror reversals, `IsAbsent`/`IsExempt` distinct from `0`, and synthetic Manipur demo fixtures (zero real PII).
  - Offline headless Chromium PDF renderer with HTML sanitization, outbound network isolation, and 5 templates (`fee_receipt_a5.html` with `COPY` reprint watermark, `report_card_a4.html`, `id_card_cr80.html` `85.60mm × 53.98mm`, `transfer_certificate_a4.html`, `admission_form_a4.html`).
- **P1 Full ERP Modules**:
  - `Timetable`, `Staff & HR`, `Payroll` (`DR 5000 / CR 2200 + 2210`, mirror reversals, `payslip_a5.html`), `Library`, `Transport`, `Inventory`, `Hostel`, `LMS`, and `Events` (`database/migrations/0002_p1_full_erp.sql`).
- **Cross-Platform Flutter Client & Packages**:
  - `packages/design_system` (Material 3 adaptive shell, INR lakh/crore formatting), `packages/generated_dart_client` (web-safe conditional TLS pinning), and `clients/omega_school_app` (`android`, `ios`, `web`, `windows`, `linux`) with `en`, `hi`, `mni`, and `mni_Mtei` localization.
  - 16 live-wired interactive P0+P1 screens including the 3-tab Operations & Security Console (`Health & Pairing`, `Security & Audit`, `Encrypted Backups`) and persistent offline sync queue.
- **Security, Hardening & Real-Time**:
  - Loopback-only one-time `/bootstrap`, rotating refresh tokens with reuse family revocation, single-use QR pairing & device revocation, TOTP MFA enrollment/verification (`/auth/mfa/enroll`, `/auth/mfa/verify`), microsecond-deterministic SHA-256 audit hash-chain (`GET /audit-events`, `GET /audit-events/verify-chain`), live encrypted portable backups (`GET /backups`, `POST /backups/run`), and rate limiting.
  - Real-time PII-free SignalR broadcasts on `/hubs/school` (`NoticePublished`, `PaymentRecorded`, `AttendanceUpdated`, `ResultsPublished`, `BackupCompleted`) and restricted local IPC (`OmegaSchool_Control_v1`).
- **Testing, Packaging & Supply Chain**:
  - Unit, PostgreSQL Testcontainers integration, OWASP security hardening, multi-script Indic/Meitei Mayek golden PDF, SignalR/IPC, and deployment CLI test suites.
  - `tests/security/`, `tests/performance/` (50-VU k6 LAN load & soak), `tests/installer/`, and `tests/recovery/` harnesses.
  - Windows Inno Setup offline installer (`OmegaSchoolERP.iss`), `.NET 10` transactional `InstallerHelper`, `ServerManager`, `Updater` (anti-rollback + SHA-256), and `Recovery`.
  - GitHub Actions CI (`ci-linux.yml`, `ci-windows.yml`) with transitive NuGet vulnerability audit gate, CycloneDX 1.7 JSON SBOM artifact upload, and tag-driven `release.yml` publishing unified `SHA256SUMS.txt`.
