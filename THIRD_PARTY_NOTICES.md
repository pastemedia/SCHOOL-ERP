# Third-Party Notices & Dependency License Register

Omega School ERP is licensed under Apache-2.0. Below is the initial SPDX license register for core runtime, build, packaging, and font dependencies. Audit transitive dependencies and generate a full SBOM (`syft` / `osv-scanner`) before every production release.

| Component | Upstream | SPDX License | Usage | Bundled in Windows Setup |
|---|---|---|---|---|
| .NET 10 Runtime / ASP.NET Core | dotnet/runtime, dotnet/aspnetcore | MIT | Backend API, Worker, InstallerHelper | Yes (self-contained) |
| EF Core & Npgsql | dotnet/efcore, npgsql/efcore.pg | MIT / PostgreSQL | ORM & PostgreSQL driver | Yes |
| PostgreSQL | postgres/postgres | PostgreSQL | Dedicated loopback database | Yes (staged via manifest) |
| Serilog | serilog/serilog | Apache-2.0 | Structured redacted logging | Yes |
| OpenTelemetry .NET | open-telemetry/opentelemetry-dotnet | Apache-2.0 | Local metrics & tracing | Yes |
| FluentValidation | FluentValidation/FluentValidation | Apache-2.0 | Request/domain validation | Yes |
| ClosedXML | ClosedXML/ClosedXML | MIT | XLSX import/export | Yes |
| CsvHelper | JoshClose/CsvHelper | MS-PL / Apache-2.0 | CSV import/export | Yes |
| QRCoder | codebude/QRCoder | MIT | Opaque pairing & ID QR codes | Yes |
| Scriban | scriban/scriban | BSD-2-Clause | Safe HTML template engine | Yes |
| Playwright .NET / Chromium | microsoft/playwright-dotnet | Apache-2.0 / BSD-3-Clause | Sandboxed offline PDF renderer | Yes (staged via manifest) |
| Otp.NET | kspearrin/Otp.NET | MIT | TOTP MFA for privileged remote logins | Yes |
| Flutter / Dart | flutter/flutter | BSD-3-Clause | Desktop, mobile & web client | Client builds |
| Riverpod / Dio / Drift / go_router | pub.dev | MIT / BSD-3-Clause | State, HTTP, SQLite cache, routing | Client builds |
| Inno Setup | jrsoftware/issrc | Inno Setup License | Single offline Windows installer | Build tool |
| restic | restic/restic | BSD-2-Clause | Encrypted snapshot backups (optional) | Optional staged |
| cloudflared | cloudflare/cloudflared | Apache-2.0 | Opt-in outbound HTTPS tunnel | Optional staged |
| Roboto (Regular, Medium, Bold) | Flutter material fonts | Apache-2.0 | Offline UI text | Client builds |
| Noto Fonts (Sans, Devanagari, Bengali, Meetei Mayek) | notofonts | OFL-1.1 | Multi-script UI & PDF rendering | Yes (when staged) |

> Do not vendor GPL/AGPL code (e.g. GibbonEdu) into the Apache-2.0 binaries without explicit license compliance review.
