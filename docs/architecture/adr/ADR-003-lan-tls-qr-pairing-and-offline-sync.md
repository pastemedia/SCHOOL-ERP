# ADR-003: LAN TLS Certificate Pinning, QR Pairing & Offline Sync Engine

- **Status:** Accepted
- **Date:** 2026-12-27

## Context
Schools operate on private Wi-Fi/LAN without public domains or internet access. Native apps must connect securely without disabling TLS validation globally, and teachers need offline-capable attendance/draft marks without risking duplicate writes or silent overwrites.

## Decision
1. Advertise a minimal mDNS service (`_omegaschool._tcp.local`) exposing only `instanceId` and `apiVersion` — never student or school PII.
2. Generate a school-local TLS certificate on first setup and expose its SPKI SHA-256 fingerprint inside a **single-use, short-lived QR pairing token** issued by the administrator (`POST /api/v1/pairing/tokens`).
3. Flutter clients verify the server's certificate pin on every HTTPS connection via a custom `HttpClientAdapter`. Blanket TLS bypass callbacks are forbidden. Normal login credentials are still required after device pairing.
4. Implement an explicit **command-based offline sync engine**:
   - Local cache uses Drift SQLite with minimized, role-scoped data protected by platform secure storage keys (`flutter_secure_storage`) and wiped on logout or revocation.
   - Offline writes append to `PendingCommandQueue` with `client_command_id`, `base_version`, and local timestamp — rendered as **Pending**, never confirmed.
   - `POST /api/v1/sync/commands` deduplicates by `client_command_id`, re-authorizes every command server-side, detects conflicts via `base_version` (never trusting client clocks), and writes incremental entries to `system.change_feed`.
   - `GET /api/v1/sync/changes?cursor=...` returns scope-filtered deltas and revocation tombstones; expired cursors or role changes trigger `FullResyncRequired`.
   - Official fee receipts require live server confirmation (no official offline receipts in MVP).

## Consequences
- LAN operation remains encrypted and authenticated with zero public DNS/CA dependency.
- Offline conflicts are surfaced safely instead of silently losing attendance or fee data.
