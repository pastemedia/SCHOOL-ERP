using System.Diagnostics;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging;
using Npgsql;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Worker.Backups;

public sealed record BackupManifest(
    Guid SchoolId,
    string SchemaVersion,
    DateTimeOffset CreatedAtUtc,
    string DatabaseDumpFileName,
    string DatabaseDumpSha256,
    int AttachmentCount,
    Dictionary<string, string> AttachmentHashes,
    Dictionary<string, long> TableRowCounts,
    decimal TotalDebit,
    decimal TotalCredit,
    bool IsLedgerBalanced);

public sealed record BackupResult(
    string BundlePath,
    long SizeBytes,
    string BundleSha256,
    BackupManifest Manifest);

public sealed record RestoreVerificationResult(
    bool Success,
    Dictionary<string, long> RestoredRowCounts,
    decimal TotalDebit,
    decimal TotalCredit,
    bool IsLedgerBalanced,
    string Message);

public sealed class BackupRestoreService
{
    private readonly ILogger<BackupRestoreService> _logger;
    private static readonly byte[] MagicHeader = Encoding.ASCII.GetBytes("OMGBKP1\0");

    public BackupRestoreService(ILogger<BackupRestoreService> logger)
    {
        _logger = logger;
    }

    public async Task<BackupResult> CreateEncryptedBackupAsync(
        string connectionString,
        string attachmentsRootPath,
        string destinationDirectory,
        string recoveryPassphrase,
        Guid schoolId,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(recoveryPassphrase) || recoveryPassphrase.Length < 10)
        {
            throw new InvalidOperationException("Recovery passphrase must be at least 10 characters.");
        }

        Directory.CreateDirectory(destinationDirectory);
        var stagingDir = Path.Combine(Path.GetTempPath(), $"omega-bkp-{Guid.NewGuid():N}");
        Directory.CreateDirectory(stagingDir);

        try
        {
            // 1. Collect table counts and ledger balance snapshot
            await using var source = new NpgsqlConnection(connectionString);
            await source.OpenAsync(ct);
            await using var snapshot = await source.BeginTransactionAsync(System.Data.IsolationLevel.RepeatableRead, ct);
            await using var export = new NpgsqlCommand("SELECT pg_export_snapshot()", source);
            var snapshotId = (string)(await export.ExecuteScalarAsync(ct))!;
            var (rowCounts, totalDebit, totalCredit) = await CollectSnapshotMetricsAsync(source, ct);

            // 2. Run transaction-consistent pg_dump --format=custom
            var dumpFile = Path.Combine(stagingDir, "database.dump");
            await RunPgDumpAsync(connectionString, dumpFile, snapshotId, ct);
            await snapshot.CommitAsync(ct);
            var dumpSha = CryptoHelpers.Sha256Hex(await File.ReadAllBytesAsync(dumpFile, ct));

            // 3. Stage attachments + hash manifest
            var attachHashes = new Dictionary<string, string>();
            var attachStage = Path.Combine(stagingDir, "attachments");
            Directory.CreateDirectory(attachStage);
            if (Directory.Exists(attachmentsRootPath))
            {
                foreach (var file in Directory.GetFiles(attachmentsRootPath))
                {
                    var name = Path.GetFileName(file);
                    if (name.EndsWith(".tmp", StringComparison.OrdinalIgnoreCase)) continue;
                    var dest = Path.Combine(attachStage, name);
                    File.Copy(file, dest, overwrite: true);
                    attachHashes[name] = CryptoHelpers.Sha256Hex(await File.ReadAllBytesAsync(dest, ct));
                }
            }

            // 4. Write manifest.json
            var manifest = new BackupManifest(
                SchoolId: schoolId,
                SchemaVersion: "1.0.0",
                CreatedAtUtc: DateTimeOffset.UtcNow,
                DatabaseDumpFileName: "database.dump",
                DatabaseDumpSha256: dumpSha,
                AttachmentCount: attachHashes.Count,
                AttachmentHashes: attachHashes,
                TableRowCounts: rowCounts,
                TotalDebit: totalDebit,
                TotalCredit: totalCredit,
                IsLedgerBalanced: totalDebit == totalCredit);

            await File.WriteAllTextAsync(
                Path.Combine(stagingDir, "manifest.json"),
                JsonSerializer.Serialize(manifest, new JsonSerializerOptions { WriteIndented = true }),
                ct);

            // 5. Zip staged directory
            var zipPath = Path.Combine(Path.GetTempPath(), $"omega-bkp-{Guid.NewGuid():N}.zip");
            try
            {
                ZipFile.CreateFromDirectory(stagingDir, zipPath, CompressionLevel.Optimal, includeBaseDirectory: false);
                var plainBytes = await File.ReadAllBytesAsync(zipPath, ct);

                // 6. Encrypt with AES-256-GCM using PBKDF2-SHA256 derived key (portable across PCs)
                var bundleName = $"omega-backup-{DateTime.UtcNow:yyyyMMdd-HHmmss}-{Guid.NewGuid().ToString("N")[..6]}.obkp";
                var bundlePath = Path.Combine(destinationDirectory, bundleName);
                EncryptBundle(plainBytes, recoveryPassphrase, bundlePath);

                var encryptedBytes = await File.ReadAllBytesAsync(bundlePath, ct);
                var bundleSha = CryptoHelpers.Sha256Hex(encryptedBytes);

                // Sidecar hash file
                await File.WriteAllTextAsync(bundlePath + ".sha256", $"{bundleSha}  {bundleName}\n", ct);

                _logger.LogInformation("Created encrypted backup {BundleName} ({SizeBytes} bytes)", bundleName, encryptedBytes.LongLength);
                return new BackupResult(bundlePath, encryptedBytes.LongLength, bundleSha, manifest);
            }
            finally
            {
                if (File.Exists(zipPath)) File.Delete(zipPath);
            }
        }
        finally
        {
            try { Directory.Delete(stagingDir, recursive: true); } catch { /* ignore cleanup error */ }
        }
    }

    public async Task<RestoreVerificationResult> VerifyBackupByDisposableRestoreAsync(
        string bundlePath,
        string recoveryPassphrase,
        string adminConnectionString,
        CancellationToken ct = default, string? newDatabase = null, string? newFiles = null)
    {
        if (!File.Exists(bundlePath))
        {
            return new RestoreVerificationResult(false, new(), 0, 0, false, "Backup bundle file does not exist.");
        }

        // Verify sidecar SHA-256 if present
        var sidecar = bundlePath + ".sha256";
        var actualSha = CryptoHelpers.Sha256Hex(await File.ReadAllBytesAsync(bundlePath, ct));
        if (File.Exists(sidecar))
        {
            var expected = (await File.ReadAllTextAsync(sidecar, ct)).Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
            if (!string.Equals(expected, actualSha, StringComparison.OrdinalIgnoreCase))
            {
                return new RestoreVerificationResult(false, new(), 0, 0, false, "Backup SHA-256 checksum mismatch (corrupt or tampered file).");
            }
        }

        byte[] zipBytes;
        try
        {
            zipBytes = DecryptBundle(bundlePath, recoveryPassphrase);
        }
        catch (CryptographicException)
        {
            return new RestoreVerificationResult(false, new(), 0, 0, false, "Decryption failed: wrong recovery passphrase or corrupted bundle.");
        }

        if ((newDatabase == null) != (newFiles == null) || (newDatabase != null &&
            (!System.Text.RegularExpressions.Regex.IsMatch(newDatabase, @"^[a-z][a-z0-9_]{0,47}\z") || Directory.Exists(newFiles) || File.Exists(newFiles))))
            throw new ArgumentException("Use a new lowercase database name and a new attachment folder.");
        var keep = false;
        var extractDir = Path.Combine(Path.GetTempPath(), $"omega-restore-verify-{Guid.NewGuid():N}");
        Directory.CreateDirectory(extractDir);
        var tempDbName = newDatabase ?? $"omega_verify_{Guid.NewGuid():N}"[..28];

        try
        {
            using (var ms = new MemoryStream(zipBytes))
            using (var archive = new ZipArchive(ms, ZipArchiveMode.Read))
            {
                archive.ExtractToDirectory(extractDir, overwriteFiles: false);
            }

            var manifestPath = Path.Combine(extractDir, "manifest.json");
            var manifest = JsonSerializer.Deserialize<BackupManifest>(await File.ReadAllTextAsync(manifestPath, ct))
                ?? throw new InvalidOperationException("Manifest JSON is missing or invalid.");

            var files = Path.Combine(extractDir, "attachments");
            if (manifest.DatabaseDumpFileName != "database.dump" ||
                manifest.AttachmentCount != manifest.AttachmentHashes.Count ||
                (Directory.Exists(files) ? Directory.GetFiles(files, "*", SearchOption.AllDirectories).Length : 0) != manifest.AttachmentCount)
                throw new InvalidDataException("Bundle file inventory mismatch.");
            foreach (var (name, hash) in manifest.AttachmentHashes)
            {
                if (Path.GetFileName(name) != name) throw new InvalidDataException("Invalid attachment name.");
                await using var stream = File.OpenRead(Path.Combine(files, name));
                if (!Convert.ToHexString(await SHA256.HashDataAsync(stream, ct)).Equals(hash, StringComparison.OrdinalIgnoreCase))
                    throw new InvalidDataException("Attachment verification failed.");
            }
            var dumpPath = Path.Combine(extractDir, manifest.DatabaseDumpFileName);
            var dumpSha = CryptoHelpers.Sha256Hex(await File.ReadAllBytesAsync(dumpPath, ct));
            if (!string.Equals(dumpSha, manifest.DatabaseDumpSha256, StringComparison.OrdinalIgnoreCase))
            {
                return new RestoreVerificationResult(false, new(), 0, 0, false, "Database dump hash mismatch inside bundle.");
            }

            // Create disposable temporary PostgreSQL database
            await using (var adminConn = new NpgsqlConnection(adminConnectionString))
            {
                await adminConn.OpenAsync(ct);
                await using var createCmd = new NpgsqlCommand($"CREATE DATABASE \"{tempDbName}\"", adminConn);
                await createCmd.ExecuteNonQueryAsync(ct);
            }

            try
            {
                var targetBuilder = new NpgsqlConnectionStringBuilder(adminConnectionString)
                {
                    Database = tempDbName
                };
                await RunPgRestoreAsync(targetBuilder.ConnectionString, dumpPath, ct);

                targetBuilder.Pooling = false;
                await using var restored = new NpgsqlConnection(targetBuilder.ConnectionString);
                await restored.OpenAsync(ct);
                var (rowCounts, totalDebit, totalCredit) = await CollectSnapshotMetricsAsync(restored, ct);
                var balanced = totalDebit == totalCredit;
                var countsMatch = manifest.TableRowCounts.All(kv =>
                    rowCounts.TryGetValue(kv.Key, out var actual) && actual == kv.Value);

                var ok = balanced && countsMatch && totalDebit == manifest.TotalDebit && totalCredit == manifest.TotalCredit;
                if (ok && newDatabase != null)
                {
                    // Never carry existing sessions onto the replacement host.
                    await using var reset = new NpgsqlCommand("""
                        DELETE FROM identity.refresh_sessions;
                        DELETE FROM identity.pairing_tokens;
                        DELETE FROM identity.paired_devices;
                        """, restored);
                    await reset.ExecuteNonQueryAsync(ct);
                    var stage = newFiles! + ".stage-" + Guid.NewGuid().ToString("N");
                    Directory.CreateDirectory(stage);
                    try
                    {
                        foreach (var name in manifest.AttachmentHashes.Keys)
                            File.Copy(Path.Combine(files, name), Path.Combine(stage, name));
                        Directory.Move(stage, newFiles!);
                        keep = true;
                    }
                    finally { if (Directory.Exists(stage)) Directory.Delete(stage, true); }
                }
                var msg = ok
                    ? $"Verified restore into DB '{tempDbName}': all row counts match and ledger is balanced ({totalDebit:F2} == {totalCredit:F2})."
                    : $"Verification mismatch: balanced={balanced}, countsMatch={countsMatch}, debit={totalDebit:F2}, credit={totalCredit:F2}.";

                return new RestoreVerificationResult(ok, rowCounts, totalDebit, totalCredit, balanced, msg);
            }
            finally
            {
                if (!keep)
                {
                    await using var adminConn = new NpgsqlConnection(adminConnectionString);
                    await adminConn.OpenAsync(CancellationToken.None);
                    await using var dropTerm = new NpgsqlCommand(
                        "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = @datname AND pid <> pg_backend_pid()",
                        adminConn);
                    dropTerm.Parameters.AddWithValue("datname", tempDbName);
                    await dropTerm.ExecuteNonQueryAsync(CancellationToken.None);
                    await using var dropCmd = new NpgsqlCommand($"DROP DATABASE IF EXISTS \"{tempDbName}\"", adminConn);
                    await dropCmd.ExecuteNonQueryAsync(CancellationToken.None);
                    }
        }
        }
        finally
        {
            try { Directory.Delete(extractDir, recursive: true); } catch { /* ignore cleanup error */ }
        }
    }

    public static void EncryptBundle(byte[] plaintext, string passphrase, string outputPath)
    {
        var salt = RandomNumberGenerator.GetBytes(16);
        var nonce = RandomNumberGenerator.GetBytes(12);
        var key = Rfc2898DeriveBytes.Pbkdf2(passphrase, salt, 200_000, HashAlgorithmName.SHA256, 32);
        var tag = new byte[16];
        var ciphertext = new byte[plaintext.Length];

        using (var aes = new AesGcm(key, 16))
        {
            aes.Encrypt(nonce, plaintext, ciphertext, tag, MagicHeader);
        }

        using var fs = File.Create(outputPath);
        fs.Write(MagicHeader);
        fs.Write(salt);
        fs.Write(nonce);
        fs.Write(tag);
        fs.Write(ciphertext);
    }

    public static byte[] DecryptBundle(string bundlePath, string passphrase)
    {
        var all = File.ReadAllBytes(bundlePath);
        if (all.Length < MagicHeader.Length + 16 + 12 + 16 ||
            !all.AsSpan(0, MagicHeader.Length).SequenceEqual(MagicHeader))
        {
            throw new CryptographicException("Unrecognized Omega backup file format.");
        }

        var offset = MagicHeader.Length;
        var salt = all.AsSpan(offset, 16).ToArray(); offset += 16;
        var nonce = all.AsSpan(offset, 12).ToArray(); offset += 12;
        var tag = all.AsSpan(offset, 16).ToArray(); offset += 16;
        var ciphertext = all.AsSpan(offset).ToArray();

        var key = Rfc2898DeriveBytes.Pbkdf2(passphrase, salt, 200_000, HashAlgorithmName.SHA256, 32);
        var plaintext = new byte[ciphertext.Length];
        using (var aes = new AesGcm(key, 16))
        {
            aes.Decrypt(nonce, ciphertext, tag, plaintext, MagicHeader);
        }
        return plaintext;
    }

    private static async Task<(Dictionary<string, long> Counts, decimal Debit, decimal Credit)> CollectSnapshotMetricsAsync(
        NpgsqlConnection conn,
        CancellationToken ct)
    {
        var counts = new Dictionary<string, long>();
        decimal debit = 0m, credit = 0m;


        foreach (var (key, table) in new[]
                 {
                     ("students", "students.students"),
                     ("enrolments", "students.enrolments"),
                     ("invoices", "fees.invoices"),
                     ("payments", "fees.payments"),
                     ("receipts", "fees.receipts"),
                     ("journals", "finance.journals"),
                     ("journal_lines", "finance.journal_lines")
                 })
        {
            await using var cmd = new NpgsqlCommand($"SELECT COUNT(*) FROM {table}", conn);
            var scalar = await cmd.ExecuteScalarAsync(ct);
            counts[key] = Convert.ToInt64(scalar ?? 0);
        }

        await using (var sumCmd = new NpgsqlCommand(
                         "SELECT COALESCE(SUM(\"Debit\"), 0), COALESCE(SUM(\"Credit\"), 0) FROM finance.journal_lines", conn))
        await using (var reader = await sumCmd.ExecuteReaderAsync(ct))
        {
            if (await reader.ReadAsync(ct))
            {
                debit = reader.GetDecimal(0);
                credit = reader.GetDecimal(1);
            }
        }

        return (counts, debit, credit);
    }

    private static async Task RunPgDumpAsync(string connectionString, string dumpFile, string snapshotId, CancellationToken ct)
    {
        var csb = new NpgsqlConnectionStringBuilder(connectionString);
        var psi = new ProcessStartInfo
        {
            FileName = ResolvePgTool("pg_dump"),
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        psi.Environment["PGPASSWORD"] = csb.Password ?? string.Empty;
        psi.ArgumentList.Add("-h"); psi.ArgumentList.Add(csb.Host ?? "127.0.0.1");
        psi.ArgumentList.Add("-p"); psi.ArgumentList.Add(csb.Port.ToString());
        psi.ArgumentList.Add("-U"); psi.ArgumentList.Add(csb.Username ?? "postgres");
        psi.ArgumentList.Add("-d"); psi.ArgumentList.Add(csb.Database ?? "postgres");
        psi.ArgumentList.Add("--format=custom");
        psi.ArgumentList.Add("--snapshot=" + snapshotId);
        psi.ArgumentList.Add("--no-owner");
        psi.ArgumentList.Add("--no-acl");
        psi.ArgumentList.Add("-f"); psi.ArgumentList.Add(dumpFile);

        using var proc = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start pg_dump.");
        var err = await proc.StandardError.ReadToEndAsync(ct);
        await proc.WaitForExitAsync(ct);
        if (proc.ExitCode != 0)
        {
            throw new InvalidOperationException($"pg_dump failed (exit {proc.ExitCode}): {err}");
        }
    }

    private static async Task RunPgRestoreAsync(string connectionString, string dumpFile, CancellationToken ct)
    {
        var csb = new NpgsqlConnectionStringBuilder(connectionString);
        var psi = new ProcessStartInfo
        {
            FileName = ResolvePgTool("pg_restore"),
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        psi.Environment["PGPASSWORD"] = csb.Password ?? string.Empty;
        psi.ArgumentList.Add("-h"); psi.ArgumentList.Add(csb.Host ?? "127.0.0.1");
        psi.ArgumentList.Add("-p"); psi.ArgumentList.Add(csb.Port.ToString());
        psi.ArgumentList.Add("-U"); psi.ArgumentList.Add(csb.Username ?? "postgres");
        psi.ArgumentList.Add("-d"); psi.ArgumentList.Add(csb.Database ?? "postgres");
        psi.ArgumentList.Add("--no-owner");
        psi.ArgumentList.Add("--no-acl");
        psi.ArgumentList.Add("--exit-on-error");
        psi.ArgumentList.Add(dumpFile);

        using var proc = Process.Start(psi) ?? throw new InvalidOperationException("Failed to start pg_restore.");
        var err = await proc.StandardError.ReadToEndAsync(ct);
        await proc.WaitForExitAsync(ct);
        if (proc.ExitCode != 0)
        {
            throw new InvalidOperationException($"pg_restore failed (exit {proc.ExitCode}): {err}");
        }
    }

    private static string ResolvePgTool(string toolName)
    {
        var exeName = OperatingSystem.IsWindows() ? $"{toolName}.exe" : toolName;
        var overrideDir = Environment.GetEnvironmentVariable("OMEGA_PG_BIN_DIR");
        if (!string.IsNullOrWhiteSpace(overrideDir))
        {
            var custom = Path.Combine(overrideDir, exeName);
            if (File.Exists(custom)) return custom;
        }
        var bundled = Path.Combine(AppContext.BaseDirectory, "pgsql", "bin", exeName);
        if (File.Exists(bundled)) return bundled;
        var installed = Path.Combine(AppContext.BaseDirectory, "..", "pgsql", "bin", exeName);
        if (OperatingSystem.IsWindows() && File.Exists(installed)) return installed;
        return exeName;
    }
}
