# Security Policy

## Supported Versions

| Version | Supported |
| --- | --- |
| `1.x` | Yes |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report suspected vulnerabilities privately via GitHub Security Advisories (**Security > Advisories > Report a vulnerability**) on `pastemedia/SCHOOL-ERP`. Include:
- Affected component and version/commit SHA
- Steps to reproduce or proof of concept (use synthetic data only — never include real student PII)
- Potential impact and any suggested remediation

We aim to acknowledge reports within **72 hours** and coordinate disclosure once a fix is ready.

## Security Architecture Highlights
- **Network & Database Isolation**: Dedicated PostgreSQL listens strictly on `127.0.0.1` with `scram-sha-256` authentication. Clients never hold database credentials or connect to PostgreSQL directly.
- **Transport Security**: LAN HTTPS with SPKI certificate pinning distributed via expiring, single-use QR pairing tokens; global TLS bypass is forbidden.
- **Authentication & Authorization**: ASP.NET Core Identity with lockout, rotating refresh tokens with family-level reuse revocation, TOTP MFA enrollment/verification enforced for privileged remote logins, and server-side resource-level authorization on every endpoint.
- **Audit & Tamper Evidence**: Financial journals and published exam results are immutable (mirror reversals / `ResultRevision` only). Audit events use a microsecond-deterministic SHA-256 hash chain verifiable via `GET /api/v1/audit-events/verify-chain`.
- **Uploads, Exports & PDFs**: Binary magic-byte validation on uploads (executables/HTML/SVG blocked), CSV formula injection neutralization, HTML template sanitization, and outbound network blocking inside headless Chromium.
- **Supply Chain**: Every CI build enforces a zero-vulnerability transitive NuGet audit gate and publishes a CycloneDX 1.7 JSON SBOM (`omega-school-erp-sbom`).

See [`docs/threat-model/THREAT_MODEL.md`](docs/threat-model/THREAT_MODEL.md) and [`tests/security/owasp-baseline-checklist.md`](tests/security/owasp-baseline-checklist.md) for full details.
