# School workflow audit and pilot guide

The review covers the difference between main at `6aeb538` and the test build at `8c06971`. Use a disposable school with synthetic records. This is a pilot build with a Windows x64 installer and Android debug APK. Device acceptance, signing, external providers and production data migration require separate verification.

## Self-review

These are engineering judgments on a ten-point scale. A 5 means that individual records or screens work but routine tasks have gaps. An 8 requires a connected workflow, server permissions and regression evidence. A 10 would require successful school acceptance on real devices, accessible interaction across all forms, independent financial checks and tested operational recovery. The reference points are Moodle course completion and grade visibility, ERPNext approval and ledger workflows, and WCAG 2.2 keyboard, focus and target-size guidance. No certification or measured product comparison is implied.

| Area | Before | After | Changes and remaining limits |
| --- | ---: | ---: | --- |
| Reliability and deployment | 4 | 7 | Account isolation, conflict review, pagination, packaged services and pinned TLS. Full Windows 11 setup and physical pairing remain open. |
| School management | 6 | 8 | Student correction, promotion, transfer, employee links, class assignments, schedules, exam validation and certificates. Complex bell schedules and board-specific rules need local review. |
| ERP | 5 | 7 | Concessions, billing, full refunds, payroll components, receipts and stock now have connected workflows. External settlement and statutory payroll require independent checks. |
| LMS | 4 | 8 | Courses, ordered lessons, question reuse, submitted PDFs, outcome feedback and gradebook. No SCORM import, live classroom or full academic transcript. |
| School office and integrations | 3 | 6 | Campus, visitor, health, discipline, alumni, attendance and asset registers. Relay and local model support use simulated providers in tests. Campus registration does not create independent school tenants. |
| **Equal-weight average** | **4.4** | **7.2** | **Suitable for synthetic pilot testing. Production sign-off remains open.** |

## 1. Review reliability before importing records

- Start on a clean Windows x64 test machine. Extract the Windows artifact. Verify the installer hash against the included checksums. Run the installer as an administrator and choose the school server option. The database listens on loopback port 54832. The client uses HTTPS on 54800. Keep the database port private.
- Run **Omega School Setup Token** as administrator on that PC. Use the one-time token in the new server setup screen. Keep it out of chat, screenshots and logs. The local desktop client uses the installed certificate fingerprint.
- Use a test phone on the same trusted network. Extract the Android ZIP before opening the APK. Pair with the server's LAN address and check the fingerprint on the host. A bad fingerprint must fail. Review firewall policy for private LAN access only. No external tunnel is required.
- Before upgrading older clients, reconcile outstanding drafts on the old version. Account-specific version 2 storage does not automatically import the shared version 1 queue. Verify sign-out on a shared device. Test an already-loaded attendance roster without connectivity, then change the same record on another device. Compare both versions before resolving. Financial posting requires a server connection.
- Try more than one page of students and check a late admission number at both the register and cashier desk. Deny trial-balance access, then disconnect. Check for unavailable status. Check that restricted users do not see demo balances.
- The installer smoke test runs the staged Windows helper and services on a disposable hosted runner. It checks readiness and reinstall identity. It does not automate the graphical setup wizard, power loss, upgrades from legacy installers, printing or recovery on a second machine. See [release gates](RELEASE_GATE_CHECKLIST.md) and [recovery guide](BACKUP_RECOVERY_RUNBOOK.md).

## 2. School management

1. In Settings, create a year, grades, sections, subjects and a teacher login. Assign a teacher to a class and subject. In HR link the right user to their employee record. Compare a teacher, a guardian and a principal account.
2. Enrol a student, correct a field with a reason and transfer within a year. Review the promotion roster and target capacity before confirming. Check historical results after the move. Graduation in the office register closes enrolment and needs explicit confirmation.
3. In Timetable, choose **Plan week**. Review the Monday to Friday proposal. The planner uses consecutive periods, includes existing lessons and adds at most one period per subject each day. It reports unplaced periods. Saving recomputes the plan and rejects stale previews. Use manual slots for breaks and exceptions. Assign cover on a matching weekday. Check both staff schedules and try a double booking.
4. In Exams, create grade thresholds including zero. Add multiple subjects and their own pass marks and maxima. Test 32.5 out of 50, zero, absent and exempt. A marked student with an incomplete subject set must block publication. Check the original PDF before issuing a correction with a reason. Compare the full roster with the result list because students with no draft entries at all have no result to publish.
5. Save enrolment certificates for a section. Confirm spelling, pagination and school-year data before signing. Verify the report card, identity card and certificate printouts with the actual printer.

## 3. Finance and operations

- Create a monthly grade plan, then request a flat or percentage concession for an active enrolment. Approve with a different account. Compare invoice preview and posting. Verify a partial receipt, invoice balance, cash close and journal. Use whole paise. Check the all-postings statement against the ledger. It is not a statutory period-end report.
- Configure a salary allowance and deduction. Components apply to future payroll runs across the school. Compare a sample payslip to an independently calculated reference and reconcile the journal and any mirror reversal. Test that an employee cannot read a colleague's payslip.
- Issue and return a specific library copy. Assign and end a bus seat. Allocate and vacate a hostel bed. Check capacity, dates and separately generated service invoices. Request supplies and use another account for approval. Confirm delivery only for a full shipment. Receipt updates stock once. Partial shipments and supplier invoice matching require further development.
- Direct UPI requires an enabled UPI configuration and school VPA. Confirm the bank reference independently. A QR code alone is not evidence of payment. Provider order creation for Razorpay is test-only. Use an isolated test database with `Omega__PaymentSandbox=true`, a test key ID, API secret and webhook secret. A signed INR capture is required. Do not point a test webhook at a production ledger. The tests replace HTTP transport with a fixture.
- A full online refund request requires a different approver. Verify the external return of funds before posting the refund reference. Posting creates the mirror journal, voids the receipt and reopens the invoice. It does not send money, call the provider refund API or support a partial refund.

## 4. Learning and assessment

Create a course for a subject and section. Add a competency, lesson text, a date, a secure resource URL and a prerequisite. Check draft invisibility, publish and confirm that the next lesson stays locked until completion. Check progress as a linked guardian. Repeating completion must not double count.

Attach a PDF worksheet or response up to 10 MB. Check access using an unrelated family account. Create a weighted quiz, reuse a prior four-option question with a whole-number mark value, grade an attempt and inspect the learner's feedback. Reusable questions come from accessible assessments. The gradebook displays current-enrolment homework and published assessments, including missing submissions. Official exam results remain in Exams. No credentials or answer keys belong in family views.

## 5. Office, reporting and communications

- Review school-wide counts, campus records, visitors, staff presence, assets, unresolved cases and alumni as a principal. Check restricted access with a non-management account. The deployment is for a single school. The campus register links sites to visitors and assets. It does not separate ledgers, roles or school tenants.
- **Review school priorities** shows counts by default. To generate a draft locally, configure `Omega__LocalBriefModel` with an installed model served through the Ollama-compatible loopback endpoint on port 11434. Only counts are supplied. No student case text is included. Review any draft against the counts. The application neither installs the model nor makes administrative decisions.
- Optional notice alerts require `Omega__AlertRelay` and `Omega__AlertToken` on the server. The relay must use HTTPS, authenticate the bearer token and enforce idempotency using the supplied request key. It must resolve school and section IDs to verified, consenting subscribers, apply opt-outs and manage SMS, WhatsApp or push credentials. The request contains the channel, audience identifiers, notice ID and a generic reminder. A relay acceptance is not delivery confirmation. Test using a private fixture before considering a provider. No recipients are contacted by the automated tests.

## Evidence

[Windows packaging](https://github.com/pastemedia/SCHOOL-ERP/actions/runs/52123252726) · [Linux, Flutter and Android](https://github.com/pastemedia/SCHOOL-ERP/actions/runs/52123257612) · [Source comparison](https://github.com/pastemedia/SCHOOL-ERP/compare/6aeb538...8c06971)

Local checks passed for 33 .NET tests, 16 Flutter app tests, 12 Dart API client tests and 10 design-system tests. The .NET suite includes PostgreSQL workflows, PDF generation and backup checks. Flutter analysis reported 30 informational deprecation notices. The JavaScript web build succeeded. The optional WebAssembly dry run reported incompatible secure-storage web dependencies. Browser checks used Chromium with simulated touch. Visual fixtures and automated tests do not establish that every role, form or device is defect-free.

The screenshot set groups 297 images into 160 views. Eleven browser captures cover examples of the running web app at 1440 × 900 and 390 × 844. The remaining 286 images are Flutter test renders with synthetic records, including 71 form visits per viewport and additional scroll positions. Desktop checks included Ctrl+K, search, Enter and Escape. Emulated taps covered the navigation drawer, student register and enrolment form. This sampling leaves role-specific end-to-end interactions and physical keyboard and touchscreen behavior to verify.
