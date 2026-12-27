# ADR-002: Modular Monolith & Double-Entry Finance Ledger

- **Status:** Accepted
- **Date:** 2026-12-27

## Context
A single-PC school server must stay simple to install, back up, debug, and transact atomically. Microservices add operational fragility and break cross-module transactional guarantees (e.g., recording a fee payment, allocating against invoices, issuing a sequential receipt number, and posting balanced ledger entries).

## Decision
1. Implement the backend as a **modular monolith** divided into logical PostgreSQL schemas (`identity`, `school`, `admissions`, `students`, `attendance`, `fees`, `finance`, `exams`, `docs`, `messages`, `system`) with strict C# project boundaries (`Domain -> Application -> Infrastructure -> Api / Worker`).
2. Store all currency amounts as `numeric(18,2)` (`decimal` in C#) with exact 2-decimal-place INR rounding via a `Money` value object. Binary floating-point types are forbidden for monetary calculations.
3. Enforce **double-entry accounting** in the domain layer: `Journal.CreatePosted(...)` requires `lines.Count >= 2`, non-negative line amounts (XOR debit/credit > 0), `SUM(Debit) == SUM(Credit)`, and an open `FiscalPeriod`.
4. Treat posted journals, receipts, and published exam `ResultRevision` rows as **immutable**. Corrections use approved mirror reversal journals or incremented result revisions with mandatory audit reasons.
5. Maintain an append-only, SHA-256 hash-chained `system.audit_events` log for sensitive mutations.

## Consequences
- Atomic PostgreSQL transactions guarantee fee subledger, receipt numbering, and general ledger stay reconciled even under crashes or duplicate retries.
- Clean schema isolation allows future multi-campus or service extraction if needed without prematurely paying microservice overhead.
