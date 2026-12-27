# School ERP 1.1 device pilot

Test with synthetic data, a disposable Windows x64 server and an Android device. Extract both GitHub Actions archives. Compare the Windows installer SHA-256 to checksums.json. A digest checks file integrity. Only a verified publisher signature identifies a publisher. CI produces an unsigned Windows installer and a debug APK. Debug builds from different runners may have different signing identities. Use a fresh device profile and reconcile offline drafts before changing installations.

## Review since the five-phase pilot

My engineering assessment rises from 7.2 to 7.6 out of 10, using the [original rubric](SCHOOL_WORKFLOWS_AUDIT.md). The equal-weight scores are reliability 7, school management 8, ERP 7, LMS 9 and office/integrations 7. The new coverage includes Moodle-style hosted content links and transcript access, ERPNext-style payroll review and checks for keyboard dismissal. This is a feature assessment. There is no accessibility certification, payroll opinion or production acceptance.

## Pilot exercises

1. Give each school its own Windows server, TLS identity, database and backups. Pair using the school QR data. In Sign In, open Paired schools and choose Remember this server on this device. Sign out, pair a second school and repeat. Selecting an address restores its device ID and pin and requires sign-in. Use Forget pairing to remove it locally. Never share a device profile between unrelated users. There is no shared tenant database or cross-school administrator console.
2. In LMS, create an empty draft. Host the unpacked content at a trusted HTTPS folder ending in a slash. Choose Import SCORM and select the UTF-8 imsmanifest.xml from that package. Check all links before publishing. The importer reads the default organization, up to 100 launchable entries and 512 KB of XML. It rejects DTDs, xml:base and external resource paths. Content opens in a separate browser. Course completion is manual. SCORM runtime scores, sequencing rules and ZIP hosting are outside this importer.
3. Schedule live class with date, explicit time zone, instructions and a trusted HTTPS meeting link. Learners join using the meeting provider. Check lobby and recording settings separately. Video and attendance are managed by that provider.
4. In Gradebook select a student and open Academic transcript. Review current published revisions across exams, then save the text privately. AB, EX and 0 have distinct meanings. This is an internal history. Official signed board transcripts require school approval.
5. Check each employee's payslip in the payroll draft before posting. Posting reconciles each net amount and run totals under a database lock. Verify employee eligibility, contribution ceilings, employer shares, tax and filings independently. Salary components alone cannot determine statutory compliance.
6. For test orders enable only Omega__PaymentSandbox on an isolated fixture. Live Razorpay requires a separate installation, Omega__LivePayments=true, sandbox off, a live key, encrypted API and webhook secrets and signed capture events. Never enable live mode in this pilot. The order ID must be used with an authorized checkout. Capture does not prove bank settlement. Require an independent check of settlement reports, fees, refunds and bank deposits. Never expose the entire school API to receive webhooks.
7. Test notice relay routing and opt-outs using controlled recipients before rollout. Provider credentials, recipient consent, device pairing, Windows printing, recovery, screen reader behavior and end-to-end real-device tests remain acceptance gates. Follow the [device checklist](RELEASE_GATE_CHECKLIST.md).

## Signing on a controlled release machine

For Android place an untracked key.properties under clients/omega_school_app/android with storeFile, keyAlias, storePassword and keyPassword. Use a protected external keystore, then build with flutter build apk --release and verify with apksigner verify --print-certs. Release packaging no longer falls back to debug signing.

For Windows run deployment/installer/scripts/sign-installer.ps1 with -Thumbprint and -TimestampUrl on the packaging workstation using Windows SDK SignTool, the publisher's current-user certificate and an approved timestamp service. The script checks the timestamp and signer and rewrites the checksum after signing. These steps require school-controlled signing identities.
