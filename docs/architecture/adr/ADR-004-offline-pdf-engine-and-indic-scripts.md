# ADR-004: Offline Sandboxed Chromium PDF Engine & Indic Script Support

- **Status:** Accepted
- **Date:** 2026-12-27

## Context
Omega School ERP differentiates through print quality: A5/thermal fee receipts, A4 report cards, Transfer Certificates, and standard CR80 (`85.60mm x 53.98mm`) ID cards with school branding and opaque QR codes. Schools in Manipur require reliable shaping for **English**, **Hindi (Devanagari)**, **Manipuri (Bengali script)**, and **Manipuri (Meitei Mayek)**.

## Decision
1. Render documents server-side from versioned **HTML/CSS Scriban templates** (`packages/report_templates/`). Templates accept approved data variables only; arbitrary untrusted JavaScript is prohibited.
2. Run `HtmlTemplateSanitizer` before rendering to strip `<script>`, inline `on*` handlers, `<iframe>`, and `javascript:` URLs.
3. Render HTML to PDF via **Playwright .NET / headless Chromium** with:
   - Outbound network requests aborted (100% offline capable).
   - Concurrency semaphore capped at **2 simultaneous renders** to protect memory on 8–16 GB school PCs.
   - Strict render timeout (30s) and executable resolution order: `OMEGA_CHROME_PATH` -> bundled Playwright Chromium -> system Chrome/Chromium.
4. Use licensed **Noto fonts** (OFL-1.1): `Noto Sans`, `Noto Sans Devanagari`, `Noto Sans Bengali`, and `Noto Sans Meetei Mayek`, embedded locally via `@font-face` when staged.
5. Persist every issued document's `ContentSha256`, `TemplateVersionId`, and `PrintCount` in `docs.document_issues`. Reprinting a receipt preserves the exact receipt number, adds a `COPY` watermark, and logs an audit event.

## Consequences
- Complex Indic ligatures and Meitei Mayek shaping match modern browser quality identically across Windows and Linux.
- Offline Chromium binaries add installer size (~150 MB compressed) and are staged via `fetch-offline-bundle.ps1`.
