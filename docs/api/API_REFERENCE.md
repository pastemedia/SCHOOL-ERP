# Omega School ERP — API & Real-Time Reference

The machine-readable OpenAPI 3.1.1 specification is maintained at [`packages/api_contract/openapi.v1.json`](../../packages/api_contract/openapi.v1.json) and served live at `GET /openapi/v1.json`.

## Base URL & Conventions
- **REST Base Path**: `/api/v1`
- **Default LAN Port**: `54800` (HTTPS with SPKI certificate pinning from QR pairing)
- **Authentication**: `Authorization: Bearer <accessToken>` on all non-anonymous routes
- **Idempotency**: Send `Idempotency-Key: <unique-key>` on `POST`/`PUT` mutations. Identical retries return the cached response with `X-Idempotency-Replayed: true`; mismatched payloads return `409 Conflict`.
- **Remote Flag**: Reverse proxies / tunnels set `CF-Connecting-IP` or `X-Omega-Remote: 1`, which enforces TOTP MFA for privileged roles (`SchoolAdmin`, `Principal`, `Accountant`).
- **Currency**: Exact decimal INR (`numeric(18,2)`). Never floats.

## Standard Error Envelope
```json
{
  "code": "VALIDATION_ERROR",
  "messageKey": "error.validation_error",
  "message": "Recovery passphrase must be at least 10 characters.",
  "traceId": "0HNK...",
  "details": null
}
```

## Real-Time SignalR Hub (`/hubs/school`)
- **Authentication**: Required (`[Authorize]`). Connect with `Authorization: Bearer <token>` header or `?access_token=<token>` query string (for WebSocket/LongPolling browser & native clients).
- **Scoping**: Clients join `school:{schoolId}` automatically on connect.
- **Broadcast Events** (all payloads are strictly PII-free summary notifications):

| Event Name | Trigger Endpoint | Payload Fields |
|---|---|---|
| `NoticePublished` | `POST /api/v1/notices` | `noticeId`, `title`, `priority`, `publishedAtUtc` |
| `PaymentRecorded` | `POST /api/v1/payments` | `paymentId`, `receiptNumber`, `method`, `occurredAtUtc` |
| `AttendanceUpdated` | `POST /api/v1/attendance/batch` | `sessionId`, `sectionId`, `sessionDate`, `recordCount` |
| `ResultsPublished` | `POST /api/v1/results/{examId}/publish` | `examId`, `publishedCount`, `publishedAtUtc` |
| `BackupCompleted` | `POST /api/v1/backups/run` | `backupRunId`, `status`, `isVerified`, `completedAtUtc` |

## Endpoint Groups

| Domain | Representative Routes |
|---|---|
| **Health & Bootstrap** | `GET /health/live`, `GET /health/ready`, `POST /bootstrap` (loopback-only, one-time) |
| **Auth, MFA & Audit** | `POST /auth/login`, `POST /auth/refresh`, `POST /auth/logout`, `POST /auth/mfa/enroll`, `POST /auth/mfa/verify`, `GET /me`, `GET /audit-events`, `GET /audit-events/verify-chain` |
| **QR Pairing & Devices** | `POST /pairing/tokens`, `POST /pairing/redeem`, `GET /pairing/devices`, `POST /pairing/devices/{id}/revoke` |
| **Backups** | `GET /backups`, `POST /backups/run` |
| **School Config (`SCH`)** | `GET/PUT /school`, `/academic-years`, `/grade-levels`, `/sections`, `/subjects`, `/users` |
| **Admissions (`ADM`)** | `/admissions/applications` (workflow transitions), CSV preview & commit |
| **Students & Guardians (`STU`/`GUA`)** | `/students`, `/students/{id}/id-card/pdf`, `/students/{id}/withdraw`, `/guardians` |
| **Attendance (`ATT`)** | `GET /attendance/sheet`, `POST /attendance/batch`, audited corrections |
| **Fees & Ledger (`FEE`/`ACC`)** | `/fees/heads`, `/fees/plans`, `/fees/concessions`, `/fees/invoices/run`, `POST /payments`, `POST /payments/{id}/reverse`, `/finance/cash-sessions`, `/finance/trial-balance`, `/finance/fiscal-periods/{id}/lock` |
| **Exams (`EXM`)** | `/exams`, `POST /exams/{examId}/marks` (`IsAbsent`/`IsExempt` distinct from `0`), `POST /results/{examId}/publish`, `GET /students/{studentId}/results` |
| **Documents & PDF (`DOC`)** | `POST /attachments`, `GET /templates`, `GET /receipts/{id}/pdf` (`COPY` watermark on reprint), report cards, CR80 ID cards, TCs |
| **Notices & Reports (`MSG`/`RPT`)** | `GET/POST /notices`, `POST /notices/{id}/acknowledge`, `POST /reports/jobs`, export downloads |
| **Offline Sync (`SYNC`)** | `/sync/baseline`, `/sync/changes`, `/sync/commands` |
| **P1 Full ERP** | `/timetable/*`, `/staff/*`, `/payroll/runs/*` (including A5 payslip PDF), `/library/*`, `/transport/*`, `/inventory/*`, `/hostel/*`, `/lms/*`, `/events/*` |

## Rate Limits
- `auth`: 20 requests / minute
- `pairing`: 10 requests / minute
- `reports`: 15 requests / minute
- Exceeding limits returns `429 Too Many Requests`.
