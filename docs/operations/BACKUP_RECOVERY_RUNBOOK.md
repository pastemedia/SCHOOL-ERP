# Backup and replacement-server recovery

Keep three copies on two types of media, including one disconnected copy. Store the recovery passphrase separately. Aim for daily backups and rehearse a four-hour recovery monthly. Record actual elapsed time and lost work. These are targets until measured on school equipment.

## Create and check

1. In Server Manager, open Encrypted Backups. Pause attachment changes during the backup. Copy the .obkp and matching .obkp.sha256 to protected storage. The database uses a PostgreSQL snapshot. The attachment directory is copied separately.
2. Created means a bundle was written. Restore tested means the server decrypted it, checked the dump and attachment inventory and hashes, restored into a disposable database and checked recorded table counts and balanced ledger totals. A failed drill leaves the bundle unverified. Check free space, PostgreSQL client tools, permissions and service logs. Old verification flags are cleared during the upgrade.
3. On an isolated replacement PC install the matching server version and compatible PostgreSQL tools. Ensure pg_restore is available. Use a protected temporary directory and sufficient space for the decrypted archive, attachments and database. Set OMEGA_RECOVERY_CONNECTION through a secure process environment to an existing maintenance database on the replacement host. The operator needs database creation and removal privileges. Keep this credential out of shell history. Use trusted school bundles only.
4. From the installed recovery folder run the following commands. Enter the passphrase at the prompt. The first command only compares the sidecar checksum. The second performs a disposable restore. Stop on any nonzero exit code.

```powershell
.\OmegaSchool.Recovery.exe --bundle E:\school.obkp
.\OmegaSchool.Recovery.exe verify --bundle E:\school.obkp
```

## Stage and cut over

1. Fence the original server, stop writers and disconnect its tunnel. Preserve its configuration and take a final backup if possible. Record the last receipt and attendance batch.
2. Stage a new database and a new directory. Both must be unused. Use a lowercase database name starting with a letter.

```powershell
.\OmegaSchool.Recovery.exe restore --bundle E:\school.obkp --target school_recovered --files D:\School\RecoveredFiles
```

3. On success the staged database has no refresh sessions, pairing tokens or paired devices. Remove the recovery connection from the environment. Check temporary storage after an interruption. Never promote a failed or partial stage.
4. Cutover is manual. Grant the service identity access to the staged database and directory. Configure the replacement service to use both together. Provision fresh signing keys, TLS, machine secrets and integration credentials. Check MFA recovery with the designated administrator. Keep external dispatch and the tunnel disabled during validation.
5. Start the API in isolation. Verify school identity, year, permissions, enrolment counts, sample documents and receipts, ledger balances and outstanding fees. Compare with independent records. Record any gap after the backup timestamp. Obtain school sign-off before opening access. Re-pair devices, test revocation, switch the tunnel to the replacement and confirm only one server can accept writes.
6. Before new writes, rollback by stopping the replacement and restoring the original configuration, database and files as one set. After writes, freeze both systems, preserve both copies and reconcile changes under school approval before switching. Never run both as writers.
