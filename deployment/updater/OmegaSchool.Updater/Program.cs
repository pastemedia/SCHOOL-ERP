using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace OmegaSchool.Updater;

public sealed record UpdateManifest(
    string Version,
    string MinCompatibleClientVersion,
    string Channel,
    string PayloadFileName,
    string PayloadSha256,
    bool RequiresMigration,
    DateTimeOffset PublishedAtUtc,
    string? SignatureBase64 = null);

public static class UpdateManifestValidator
{
    public static string GetCanonicalPayload(UpdateManifest manifest) =>
        $"{manifest.Version}|{manifest.MinCompatibleClientVersion}|{manifest.Channel}|{manifest.PayloadFileName}|{manifest.PayloadSha256}|{manifest.RequiresMigration}";

    public static string SignManifest(UpdateManifest manifest, RSA privateKey)
    {
        var data = Encoding.UTF8.GetBytes(GetCanonicalPayload(manifest));
        var sig = privateKey.SignData(data, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        return Convert.ToBase64String(sig);
    }

    public static (bool Valid, string Reason) VerifySignature(UpdateManifest manifest, string publicKeyPem)
    {
        if (string.IsNullOrWhiteSpace(manifest.SignatureBase64))
        {
            return (false, "Manifest signature is missing.");
        }

        byte[] sigBytes;
        try
        {
            sigBytes = Convert.FromBase64String(manifest.SignatureBase64.Trim());
        }
        catch (FormatException)
        {
            return (false, "Manifest signature is not valid Base64.");
        }

        try
        {
            using var rsa = RSA.Create();
            rsa.ImportFromPem(publicKeyPem);
            var data = Encoding.UTF8.GetBytes(GetCanonicalPayload(manifest));
            var ok = rsa.VerifyData(data, sigBytes, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
            return ok
                ? (true, "Manifest signature verified.")
                : (false, "Manifest RSA-SHA256 signature verification failed.");
        }
        catch (Exception ex) when (ex is CryptographicException or ArgumentException)
        {
            return (false, $"Manifest signature verification error: {ex.Message}");
        }
    }

    public static (bool Valid, string Reason) Validate(
        UpdateManifest manifest,
        string currentVersion,
        string? payloadPath = null,
        string? publicKeyPem = null)
    {
        if (!Version.TryParse(manifest.Version, out var targetVer) ||
            !Version.TryParse(currentVersion, out var curVer))
        {
            return (false, "Invalid semantic version string.");
        }

        // Anti-rollback check: refuse downgrades unless explicitly performed via approved recovery
        if (targetVer < curVer)
        {
            return (false, $"Anti-rollback blocked downgrade from {curVer} to {targetVer}.");
        }

        if (string.IsNullOrWhiteSpace(manifest.PayloadSha256) || manifest.PayloadSha256.Length != 64)
        {
            return (false, "Manifest payload SHA-256 digest is missing or malformed.");
        }

        if (!string.IsNullOrWhiteSpace(publicKeyPem))
        {
            var (sigValid, sigReason) = VerifySignature(manifest, publicKeyPem);
            if (!sigValid)
            {
                return (false, sigReason);
            }
        }

        if (payloadPath is not null)
        {
            if (!File.Exists(payloadPath))
            {
                return (false, "Staged update payload file does not exist.");
            }
            var actual = Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(payloadPath)));
            if (!string.Equals(actual, manifest.PayloadSha256, StringComparison.OrdinalIgnoreCase))
            {
                return (false, "Update payload SHA-256 verification failed.");
            }
        }

        return (true, "Update manifest verified.");
    }
}

public static class Program
{
    public static int Main(string[] args)
    {
        var manifestPath = args.SkipWhile(a => a != "--manifest").Skip(1).FirstOrDefault();
        var currentVer = args.SkipWhile(a => a != "--current-version").Skip(1).FirstOrDefault() ?? "1.0.0";
        var payloadPath = args.SkipWhile(a => a != "--payload").Skip(1).FirstOrDefault();
        var publicKeyPath = args.SkipWhile(a => a != "--public-key").Skip(1).FirstOrDefault();

        if (string.IsNullOrEmpty(manifestPath) || !File.Exists(manifestPath))
        {
            Console.WriteLine("Usage: OmegaSchool.Updater --manifest <manifest.json> --current-version <semver> [--payload <file>] [--public-key <pub.pem>]");
            return 1;
        }

        string? publicKeyPem = null;
        if (!string.IsNullOrEmpty(publicKeyPath))
        {
            if (!File.Exists(publicKeyPath))
            {
                Console.Error.WriteLine($"Public key file not found: {publicKeyPath}");
                return 2;
            }
            publicKeyPem = File.ReadAllText(publicKeyPath);
        }

        var manifest = JsonSerializer.Deserialize<UpdateManifest>(File.ReadAllText(manifestPath));
        if (manifest is null)
        {
            Console.Error.WriteLine("Failed to parse update manifest.");
            return 2;
        }

        var (valid, reason) = UpdateManifestValidator.Validate(manifest, currentVer, payloadPath, publicKeyPem);
        Console.WriteLine(JsonSerializer.Serialize(new { valid, reason, targetVersion = manifest.Version }));
        return valid ? 0 : 3;
    }
}
