using System.Security.Cryptography;
using System.Text.Json;

namespace OmegaSchool.Updater;

public sealed record UpdateManifest(
    string Version,
    string MinCompatibleClientVersion,
    string Channel,
    string PayloadFileName,
    string PayloadSha256,
    bool RequiresMigration,
    DateTimeOffset PublishedAtUtc);

public static class UpdateManifestValidator
{
    public static (bool Valid, string Reason) Validate(
        UpdateManifest manifest,
        string currentVersion,
        string? payloadPath = null)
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

        if (string.IsNullOrEmpty(manifestPath) || !File.Exists(manifestPath))
        {
            Console.WriteLine("Usage: OmegaSchool.Updater --manifest <manifest.json> --current-version <semver> [--payload <file>]");
            return 1;
        }

        var manifest = JsonSerializer.Deserialize<UpdateManifest>(File.ReadAllText(manifestPath));
        if (manifest is null)
        {
            Console.Error.WriteLine("Failed to parse update manifest.");
            return 2;
        }

        var (valid, reason) = UpdateManifestValidator.Validate(manifest, currentVer, payloadPath);
        Console.WriteLine(JsonSerializer.Serialize(new { valid, reason, targetVersion = manifest.Version }));
        return valid ? 0 : 3;
    }
}
