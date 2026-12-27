# Release Gate Checklist (Windows VM & Physical Device Validation)

Automated Linux CI and cross-compilation cover backend logic, PostgreSQL migrations, RBAC, finance invariants, offline sync, backup/restore, PDF generation, Flutter tests, Web builds, and Android APK compilation. Complete the manual gates below before piloting in a live school:

## 1. Windows Offline Installer (`OmegaSchoolERP_Setup.exe`)
- [ ] Run `deployment/installer/scripts/fetch-offline-bundle.ps1` and verify all SHA-256 hashes match `bundle-manifest.json`.
- [ ] Compile signed installer via `iscc deployment/installer/OmegaSchoolERP.iss`.
- [ ] Install on a **clean Windows 11 x64 VM** with internet disconnected: UAC prompt accepted, zero manual commands, admin bootstrap completed, receipt printed.
- [ ] Reboot VM without logging into Windows; confirm `OmegaSchoolDB` and `OmegaSchoolAPI` start automatically and answer LAN requests.
- [ ] Test UAC denial (no half-install left behind).
- [ ] Test pre-existing unrelated PostgreSQL instance (remains untouched).
- [ ] Kill installer mid-run at journal steps; confirm next run resumes or rolls back only owned artifacts.
- [ ] Test uninstall (leaves `%ProgramData%\Omega\SchoolERP\` intact) and reinstall recovery.
- [ ] Verify port `5432` and dedicated DB port are **not** reachable from another LAN PC.
- [ ] Complete 10 consecutive clean VM installs with zero unhandled failures.

## 2. Mobile & LAN Pairing (Physical Devices)
- [ ] Pair real Android and iOS devices via QR over school Wi-Fi (test local-network permission prompt on iOS).
- [ ] Confirm expired or already-redeemed QR tokens are rejected.
- [ ] Confirm mismatched TLS certificate pin is rejected (no silent trust).
- [ ] Toggle airplane mode, queue attendance batch draft, reconnect, verify server sync without duplicate records.
- [ ] Revoke paired device from admin panel; confirm cached data clears on next online check.

## 3. Multi-Script Print Quality & Dimensions
- [ ] Print and visually verify English, Hindi (Devanagari), Manipuri (Bengali script), and Manipuri (Meitei Mayek) conjuncts/ligatures on A5 fee receipt, A4 report card, and CR80 ID card.
- [ ] Measure printed CR80 ID card (`85.60mm x 53.98mm`) and scan opaque QR code with mobile camera.
- [ ] Confirm reprinted receipt carries identical receipt number and visible `COPY` watermark.

## 4. Disaster Recovery Drill
- [ ] Back up to external USB disk, restore onto a second clean PC using recovery passphrase, verify row counts & balanced ledger, record measured RPO/RTO.
