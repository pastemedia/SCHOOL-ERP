# Backup, Recovery & PC Migration Runbook

## Recovery Targets
- **MVP RPO:** <= 24 hours (with successful daily encrypted backup to external disk/NAS)
- **MVP RTO:** <= 4 hours (on a qualified spare Windows PC during rehearsed drill)
- **Retention Schedule (3-2-1):** 14 daily, 8 weekly, 12 monthly snapshots. Keep at least one offline/disconnected copy to protect against ransomware.

## What Is Backed Up
1. Transaction-consistent PostgreSQL logical dump (`pg_dump --format=custom`).
2. Attachment manifest (SHA-256 per opaque blob) and attachment files.
3. School configuration metadata (excluding machine-bound DPAPI blobs).
4. Portable recovery manifest (`manifest.json` with schema version, school ID, UTC timestamp, row counts, ledger net balance check, and SHA-256 checksum).
5. Encrypted using **AES-256-GCM** (or optional `restic`) with the school's separate **Recovery Passphrase**. Store the passphrase offline in a locked school register — there is no vendor backdoor.

## Monthly Restore Drill
1. Open **Omega Server Manager** -> **Backup & Recovery** -> **Verify Latest Backup**.
2. Confirm the automated check restores into a **disposable** temporary PostgreSQL database (never overwriting the live DB).
3. Verify table row counts, `SUM(debit) == SUM(credit)` on `finance.journal_lines`, and sample receipt PDF generation.
4. Record actual date, elapsed duration (RTO), and verifier name.

## Replacing a Failed Server PC
1. Install `OmegaSchoolERP_Setup.exe` on the replacement Windows PC (choose **Set up this PC as school server**).
2. Connect the external backup drive and enter the school's **Recovery Passphrase**.
3. Run `OmegaSchool.Recovery restore --bundle <path> --target <db>` (or use the Server Manager Recovery wizard):
   - Verifies bundle SHA-256 and decrypts payload.
   - Restores into a provisional database, validates schema compatibility, row counts, and ledger balance.
   - Takes a pre-restore backup if any existing live DB is present.
   - Swaps live pointer, rotates refresh/pairing tokens, and marks school online.
4. Re-pair staff/parent phones if server IP or certificate fingerprint changed.
5. Fence the old PC offline/read-only before allowing new writes — never run two authoritative writers simultaneously.
