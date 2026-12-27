# Contributing to Omega School ERP

Thank you for contributing! **Omega School ERP** is licensed under [Apache-2.0](LICENSE).

## Engineering Guardrails
Before opening a pull request, review [`AGENTS.md`](AGENTS.md). Key invariants:
1. **Clean Boundaries**: `server/OmegaSchool.Domain` must have zero dependencies on ASP.NET Core, EF Core, HTTP, or UI.
2. **Finance & Academic Correctness**:
   - Store currency strictly as `numeric(18,2)` (`decimal` in C#). Never use `float`/`double`.
   - Posted `Journal` entries must balance (`SUM(Debit) == SUM(Credit)`), use non-negative XOR lines, and target an open `FiscalPeriod`.
   - Never hard-delete posted financial entries, receipts, or published exam results; use mirror reversals or new `ResultRevision` records.
   - Keep `IsAbsent` / `IsExempt` strictly distinct from numeric score `0`.
3. **Security & Privacy**:
   - Enforce resource-level authorization server-side on every endpoint.
   - Never commit real student PII, keys, certificates, or tokens. Use synthetic demo fixtures only.
   - Neutralize CSV formula injection and sanitize HTML report templates.
4. **Cross-Platform Hygiene**:
   - Guard Windows-only APIs with `OperatingSystem.IsWindows()`.
   - Put all NuGet versions in `Directory.Packages.props` — never add `Version="..."` to `.csproj` files.
   - Keep fallback Material/Cupertino localization delegates enabled for `mni` / `mni_Mtei` locales in Flutter.

## Local Verification Commands
```bash
# Backend (.NET 10 LTS + Docker for Testcontainers PostgreSQL + pg_dump)
dotnet restore OmegaSchool.sln
dotnet list OmegaSchool.sln package --vulnerable --include-transitive
dotnet build OmegaSchool.sln -c Release --no-restore
dotnet test server/OmegaSchool.Tests -c Release --no-build --filter "Category=Unit"
dotnet test server/OmegaSchool.Tests -c Release --no-build --filter "Category=Integration"

# Shared Dart & Flutter packages
cd packages/design_system && flutter analyze --no-fatal-infos && flutter test
cd packages/generated_dart_client && dart analyze && dart test
cd clients/omega_school_app && flutter analyze --no-fatal-infos && flutter test && flutter build web --release
```

## Pull Request Checklist
- Keep commits focused with conventional commit prefixes (`feat`, `fix`, `docs`, `chore`, `test`).
- Update `packages/api_contract/openapi.v1.json` and `packages/generated_dart_client` whenever REST endpoints change.
- Confirm both `CI Linux` and `CI Windows Packaging` checks pass.
