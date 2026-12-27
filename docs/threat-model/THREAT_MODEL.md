# Threat Model (STRIDE) — Omega School ERP

| Threat | Category | Impact | Mitigation | Verification |
|---|---|---|---|---|
| Guardian accesses another child's records via ID guessing | Info Disclosure | High | Server-side `ResourceAuthorizationService` checks active `student_guardians` link on every request | Integration RBAC matrix test (403) |
| Teacher edits attendance/marks of unassigned class | Elevation of Privilege | High | Enforced `(teacher_id, section_id, subject_id, academic_year_id)` check on API & sync commands | Integration RBAC matrix test (403) |
| Auditor attempts write mutation | Tampering | Medium | Read-only policy rejects all mutating endpoints for Auditor role | Integration RBAC matrix test (403) |
| Duplicate fee payment on network retry | Repudiation / Integrity | High | `Idempotency-Key` middleware + unique `payment.idempotency_key` + DB transaction | Integration concurrency test |
| Stolen mobile phone with cached student data | Info Disclosure | High | Minimized scoped cache, secure keystore/keychain, token revocation + tombstone wipe on reconnect | Unit + sync revocation test |
| Malicious file upload (executable/zip/traversal) | Tampering / RCE | High | Staging allowlist, magic-byte check, block `.exe/.bat/.sh/.zip/.js`, opaque GUID filename, SHA-256 | Unit + integration upload test |
| Malicious JS / SSRF inside HTML print template | RCE / SSRF | High | `HtmlTemplateSanitizer` strips scripts/handlers; Chromium context blocks all external network requests | Unit sanitizer + PDF test |
| CSV formula injection in exported reports | Code Execution (Client) | Medium | `CsvSanitizer` prefixes cells starting with `=`, `+`, `-`, `@`, `\t`, `\r` with `'` | Unit CSV sanitizer test |
| Forged LAN server / MitM on school Wi-Fi | Spoofing | High | SPKI SHA-256 cert pinning delivered via expiring single-use QR token; no global TLS bypass | Client pinning test |
| Ransomware / disk failure on server PC | Loss / DoS | Critical | External encrypted backup (`pg_dump` + manifest + AES-256-GCM / restic) with separate recovery key | Disposable DB restore drill test |
| Tampered update package | Supply Chain | Critical | Signed manifest + SHA-256 check + anti-rollback + pre-update backup | Updater manifest unit test |
| Credential exposure in logs / diagnostics | Info Disclosure | High | Redacted structured logging, DPAPI secrets, separate bootstrap token cleared after setup | Log redaction review |

## Privacy & Minors Checklist (India DPDP Review Guidance)
- Collect minimum required student data; store optional sensitive/medical/consent records separately from directory fields.
- No mandatory Aadhaar collection or biometric storage.
- External push notifications contain **zero** grades, fees, or student names — clients fetch details after authentication.
- Confirm local school retention schedules, consent notices, and board export mappings with school legal counsel prior to production pilot.
