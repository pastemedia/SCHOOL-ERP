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
    public static int Main(string[] args)
    {
        var bundle = args.SkipWhile(a => a != "--bundle").Skip(1).FirstOrDefault();
        if (string.IsNullOrEmpty(bundle))
        {
            Console.WriteLine("Usage: OmegaSchool.Recovery --bundle <backup.obkp>");
            return 1;
        }

        var (ok, reason) = RecoveryChecksumVerifier.VerifySidecar(bundle);
        Console.WriteLine(JsonSerializer.Serialize(new { ok, reason, bundle }));
        return ok ? 0 : 2;
    }
}
