# AGENTS.md — Omega School ERP Engineering Guardrails

These rules apply to all contributors and automated coding agents working in this repository.

## 1. Architecture Boundaries
- `server/OmegaSchool.Domain` has **zero** dependencies on ASP.NET Core, EF Core, HTTP, or UI.
- `server/OmegaSchool.Application` orchestrates use cases, authorization policies, and transactions through interfaces.
- `server/OmegaSchool.Infrastructure` implements EF Core/PostgreSQL persistence, cryptography, attachments, PDF rendering, and backup adapters.
- `server/OmegaSchool.Api` handles authentication, rate limiting, middleware, OpenAPI, SignalR, and local IPC.
- Clients **never** hold database credentials, connect to port `5432`, or share database files over SMB.

## 2. Finance & Academic Invariants
- Store currency exclusively as `numeric(18,2)` (`decimal` in C#). Never use `float` or `double` for money.
- Every posted `Journal` must balance (`SUM(Debit) == SUM(Credit)`), contain non-negative lines (XOR debit/credit > 0), and target an open `FiscalPeriod`.
- Never hard-delete posted financial entries, receipts, or published exam results. Always post mirror reversal journals or create a new `ResultRevision` with an audit reason.
- Exam `IsAbsent` and `IsExempt` are strictly distinct from numeric score `0`.

## 3. Security & Privacy
- Enforce resource-level authorization server-side on **every** endpoint (e.g., Guardian -> linked active children only; Teacher -> assigned sections/subjects only; Auditor -> read/export only).
- Never commit real student PII, passwords, keys, certificates, or tokens. Use synthetic demo fixtures only.
- Never disable TLS certificate validation globally in client apps. Use pinned server certificate fingerprints from QR pairing.
- Neutralize CSV formula injection (`=`, `+`, `-`, `@`, `\t`, `\r`) on all exports.
- Sanitize all HTML report templates (`<script>`, `on*`, `javascript:` URIs disallowed) and block outbound network requests inside the Chromium PDF renderer.

## 4. Cross-Platform Code Hygiene
- Guard Windows-only APIs (`ProtectedData`, `UseWindowsService`, Named Pipe Windows ACLs, `ServiceController`) behind `OperatingSystem.IsWindows()` so Linux builds and tests remain green.
- Use central package management in `Directory.Packages.props`; do not put `Version="..."` attributes in `.csproj` files.
- Keep fallback Material/Cupertino localization delegates enabled for `mni` / `mni_Mtei` locales in Flutter.
