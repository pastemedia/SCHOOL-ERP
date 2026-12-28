using System.Security.Cryptography;
using System.Text.Json;

namespace OmegaSchool.Recovery;

public static class RecoveryChecksumVerifier
{
    public static (bool Ok, string Reason) VerifySidecar(string bundlePath)
    {
        if (!File.Exists(bundlePath)) return (false, "Backup bundle not found.");
        var sidecar = bundlePath + ".sha256";
        if (!File.Exists(sidecar)) return (false, "SHA-256 sidecar manifest not found.");

        var expected = File.ReadAllText(sidecar).Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault();
        var actual = Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(bundlePath)));
        if (!string.Equals(expected, actual, StringComparison.OrdinalIgnoreCase))
        {
            return (false, "Checksum mismatch: bundle may be corrupt or tampered with.");
        }
        return (true, $"Checksum OK ({actual[..12]}...).");
    }
}

public static class Program
{
    public static async Task<int> Main(string[] args)
    {
        var bundle = args.SkipWhile(a => a != "--bundle").Skip(1).FirstOrDefault();
        if (string.IsNullOrEmpty(bundle))
        {
            Console.WriteLine("Usage: OmegaSchool.Recovery --bundle <backup.obkp>");
            return 1;
        }

        var (ok, reason) = RecoveryChecksumVerifier.VerifySidecar(bundle);
        if (ok && args.FirstOrDefault() is "restore" or "verify")
        {
            var retain = args[0] == "restore";
            var target = args.SkipWhile(a => a != "--target").Skip(1).FirstOrDefault();
            var files = args.SkipWhile(a => a != "--files").Skip(1).FirstOrDefault();
            var connection = Environment.GetEnvironmentVariable("OMEGA_RECOVERY_CONNECTION");
            if (string.IsNullOrWhiteSpace(connection) || (retain && (target == null || files == null)))
            {
                Console.Error.WriteLine("Set OMEGA_RECOVERY_CONNECTION. Restore requires --target new_database --files new_folder.");
                return 3;
            }
            Console.Error.Write("Recovery passphrase: ");
            string pass = "";
            if (Console.IsInputRedirected) pass = Console.ReadLine() ?? "";
            else while (true)
            {
                var key = Console.ReadKey(true);
                if (key.Key == ConsoleKey.Enter) break;
                if (key.Key == ConsoleKey.Backspace && pass.Length > 0) pass = pass[..^1];
                else if (!char.IsControl(key.KeyChar)) pass += key.KeyChar;
            }
            try
            {
                var service = new OmegaSchool.Worker.Backups.BackupRestoreService(
                    Microsoft.Extensions.Logging.Abstractions.NullLogger<OmegaSchool.Worker.Backups.BackupRestoreService>.Instance);
                var result = await service.VerifyBackupByDisposableRestoreAsync(bundle, pass, connection,
                    newDatabase: retain ? target : null, newFiles: retain ? files : null);
                Console.WriteLine(JsonSerializer.Serialize(result));
                return result.Success ? 0 : 4;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine($"Recovery failed ({ex.GetType().Name}). Check bundle, PostgreSQL tools and destination permissions.");
                return 5;
            }
        }
        Console.WriteLine(JsonSerializer.Serialize(new { ok, reason, bundle }));
        return ok ? 0 : 2;
    }
}
