# School ERP 1.1.1 reliability review

Baseline [e425b1b](https://github.com/pastemedia/SCHOOL-ERP/commit/e425b1b9f37e19593fb0165a3aaef6630e14ba0f). This is a pilot assessment using the [previous rubric](SCHOOL_WORKFLOWS_AUDIT.md). Benchmarks include ERPNext ledger and reversal workflows, Moodle grade visibility and WCAG 2.2 input and focus guidance. The scores are engineering judgments. There was no independent certification.

| Area | Before | Now | Evidence and outstanding checks |
| --- | ---: | ---: | --- |
| Reliability and deployment | 7 | 8 | Ordered offline writes, batch acknowledgement checks, stale checkpoint rejection and concurrent audit inserts. Device storage failures, recovery on separate hardware and production signing still need verification. |
| School management | 8 | 9 | Attendance indexing, class-wide completeness review, mark version checks, concurrent release and corrected revision checks. Confirm school-specific policies for late enrolments and transfers. |
| ERP | 7 | 8 | Cashier ownership, identical payment retries, mismatched replay rejection, close reconciliation and single payroll reversal. Bank settlement, tax and statutory filings remain independent acceptance items. |
| LMS | 9 | 9 | Transcript regression checks include publication corrections and family scope. Hosted content still uses manual completion. No SCORM runtime score exchange. |
| School office and integrations | 7 | 8 | Audience filtering before pagination, expiry, retry states and duplicate acknowledgement handling. Separate school deployments, external delivery receipts and physical device testing remain open. |
| Equal-weight average | **7.6** | **8.4** | **9.5 requires additional acceptance evidence.** |

## Review before upgrading

Upgrade the server and client together. The exam editor expects a review endpoint and saved mark versions. The server checks the active enrolments across the whole grade on first publication. Corrections preserve prior snapshots and require a reason. Review who should be included before a transfer or late admission.

Finish pending sync and verify receipts before upgrading. Response replay now considers account, permissions and query parameters. Older cached idempotency keys may return a conflict. Check the existing receipt before retrying. The cashier screen remembers identical payment retry keys for its current lifetime only. If a connection drops, verify the server ledger before reopening the screen or retrying on another device.

Use verified copies of test data. Simulate lost connectivity during attendance, check the draft survives reopening, and sync it twice. Confirm storage failures show a warning. Explicit logout still purges local drafts. For physical acceptance follow the [release checklist](RELEASE_GATE_CHECKLIST.md).

## Verification

Local checks passed for 39 .NET tests, 28 app tests, 12 Dart API client tests and 10 design-system tests. The PostgreSQL integration tests cover concurrent duplicate payment requests, mismatched retries, closed cash sessions, payroll reversal, stale marks, simultaneous publication, transcript corrections, cross-account response isolation and eight concurrent audit writes. Flutter checks include 18 workspace screens at three sizes, notice failure and retry, exam publication and auditor controls. The app analyzer reported 32 informational deprecation notices.

## Performance

Exam publication reads current revisions for the whole exam in one query. Invoice allocation uses one invoice query per payment. Cash closing aggregates amounts in PostgreSQL. Exam and fee setup fetch independent reference lists concurrently.

Run the [synthetic roster lookup benchmark](../../tests/performance/roster-lookup.cs) with .NET 10 from the repository root.

```sh
dotnet run --file tests/performance/roster-lookup.cs -c Release
```

One local run measured these median microseconds per batch over 11 samples, including index creation. Results depend on runtime warmup and machine load.

| Rows | Repeated scan | Dictionary |
| ---: | ---: | ---: |
| 40 | 24.53 | 9.86 |
| 100 | 26.09 | 20.70 |
| 500 | 283.26 | 53.46 |
| 1,000 | 1,104.51 | 130.12 |

This measures in-memory lookup only. Small classes can see little benefit. The [LAN load and soak tests](../../tests/performance/README.md) still require a representative deployment.
