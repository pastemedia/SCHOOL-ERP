# School pilot checks

Use synthetic records until the school signs off. Record commit, devices, OS versions, operator, observed outcome and evidence for each run. Keep credentials and personal information out of screenshots.

## Upgrade

EF migrations at API startup are authoritative. Scripts 0001 and 0002 alone are historical. Script 0003 covers migrations after P1 through RefundEvidence for databases with the EF migration history. Test a populated copy first. Check existing guardian chat consent, historical verification flags and partial purchase balances. Keep the previous binaries and a matched pre-upgrade database and files for rollback.

Production releases require ANDROID_KEYSTORE_BASE64, ANDROID_STORE_PASSWORD, ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD, WINDOWS_PFX_BASE64, WINDOWS_PFX_PASSWORD and WINDOWS_CERT_THUMBPRINT in GitHub secrets. Preserve signing identities between releases. Test installation over the prior signed version and confirm local pairing and pending work survive. Debug Android builds may require a separate test device. Verify publisher and checksums on the target machines.

## Offline behaviour

| Operation | During an outage | On return |
|---|---|---|
| Attendance | Save a pending batch on a paired device with working secure storage | Sync, inspect rejected or conflicting entries and confirm server totals |
| Notices | Previously cached snapshots only | Refresh and confirm the cursor advances |
| Finance, access changes and chat | Require a live server for confirmation | Check current state before retrying |
| Sign-out | Clears local work, including queued changes | Sync first where possible and confirm zero pending items |

On a shared device a storage error requires administrator review before reuse. Revoke access from a working administration device. Test reboot after token rotation and after revocation. Test a guardian with two children, one withdrawn link, a teacher transfer, a second device and newly granted class history access. Approved members can see retained history. Explain that policy before granting chat. Review reported messages and agree retention before enabling automatic deletion.

## Delivery

Automatic push is off by default. Configure Omega__AlertRelay with an HTTPS relay and Omega__AlertToken via the service secret store. Before enabling Omega__AutomaticNoticePush review pending notices and confirm the relay checks current membership and opt-outs and deduplicates by Idempotency-Key. Pending eligible notices can be dispatched when enabled. Inspect /api/v1/access/delivery as a local administrator. Accepted means HTTP relay acceptance. Confirm delivery separately on a backgrounded phone. Investigate DeadLetter after six failed attempts. Verify the same notice is never delivered twice.

## Manual gates

- Rehearse the replacement procedure in BACKUP_RECOVERY_RUNBOOK.md on another computer.
- Check midnight and March 31 rollover, fiscal locks, payroll separation, provider settlement exports, refunds and duplicate receipts against independent calculations.
- Run k6 with synthetic users, inspect 429s and confirm attendance by reading the saved register. The soak test supports USERS_JSON containing one username and password object per virtual user. Enable STAFF_CHAT only for eligible staff. Use a test environment with appropriate test authentication.
- On physical Windows and Android devices test QR camera, Cloudflare reconnect, keyboard focus, screen readers, large text, translated forms and receipt printing.
- Test projector audio, casting interruptions, hidden notifications, missing fonts, multimedia slides and concurrent cloud edits. Record exact panel models and firmware. Check hosted lesson resume and grade exchange separately from manual completion.

## Finance acceptance

Use a copy of the school ledger. Check that each posting date belongs to exactly one unlocked period. The school time zone drives the posting date. Open the next April to March period before rollover. Lock the old period only after checking the final ledger and testing a reversal on the new date.

Payroll uses inclusive calendar dates, including weekends. A person must be marked active and their employment dates must overlap the month. Each day covered by one or more approved Unpaid, Leave without pay or LWP records is excluded once. Basic salary and flat components are prorated using paid days divided by calendar days, rounded to paise. Percentage components use the resulting basic pay. Check this policy against contracts before approving runs, especially fixed statutory amounts. A school that uses working days or different deduction rules should hold live payroll. Verify employee dates migrated from earlier versions. Use different accounts for preparation and approval.

For Razorpay, create the ERP request before initiating a full or partial refund in the provider dashboard. Subscribe the configured webhook to refund.created, refund.processed and refund.failed. Review the payment, INR amount, matching provider reference and processed event before a second staff member approves. A processed event alone does not post a reversal. Each request must match its signed amount. Only one request can be pending per payment. A partial refund preserves the receipt and reopens the refunded invoice balance. A final refund voids the receipt. Check the individual refund journals for the complete history. Check the bank settlement export independently. A UPI intent refund still needs manual bank confirmation. Never interpret a request as a transfer of funds.

## Independent comparisons

From Fees, choose Compare settlements. Paste provider references and signed gross INR amounts from a spreadsheet, excluding headers and thousands separators. Use negative amounts for posted refunds. Bank fees and taxes must be separated from the gross credit before comparison. Check the same period against the latest loaded records. The screen is limited to 200 orders and 200 refunds, so compare older data separately. From Payroll, select Check net pay and paste employee codes and independently calculated net pay. Resolve duplicates, mismatches and missing rows before approving. Neither comparison updates accounts or certifies statutory compliance.

## Concurrent reads

Run the following in a disposable test environment with Docker and the .NET SDK.

```sh
OMEGA_READ_BENCHMARK=1 dotnet test server/OmegaSchool.Tests --filter FullyQualifiedName~ConcurrentSchoolReads --logger "console;verbosity=detailed"
```

The in-process HTTP test uses PostgreSQL, a synthetic school and one authenticated administrator. It runs 50 warm-up requests followed by 20 batches of 50 concurrent reads across identity, notices, sync, student list and chat rooms. A run in this workspace measured 267 ms median and 537 ms p95. Run the separate network soak tests with multiple identities and a populated database before estimating capacity for a school.
