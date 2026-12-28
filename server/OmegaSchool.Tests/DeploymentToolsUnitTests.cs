using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Unit")]
public sealed class DeploymentToolsUnitTests
{
    private static string ResolveRepoRoot()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            if (File.Exists(Path.Combine(dir.FullName, "OmegaSchool.sln")))
            {
                return dir.FullName;
            }
            dir = dir.Parent;
        }
        throw new DirectoryNotFoundException("Could not locate repository root (OmegaSchool.sln).");
    }

    [Fact]
    public void InstallerHelper_Cli_Preflight_Bootstrap_Rollback_And_VerifyManifest()
    {
        var tempRoot = Path.Combine(Path.GetTempPath(), $"omega-ih-test-{Guid.NewGuid():N}");
        var dataRoot = Path.Combine(tempRoot, "data");
        var installRoot = Path.Combine(tempRoot, "bin");
        Directory.CreateDirectory(dataRoot);
        Directory.CreateDirectory(installRoot);
        try
        {
            // Initial preflight with no existing DB
            var rc1 = OmegaSchool.InstallerHelper.Program.Main(
                ["preflight", "--mode", "Server", "--data-root", dataRoot, "--install-root", installRoot]);
            Assert.Equal(0, rc1);

            var journalPath = Path.Combine(dataRoot, "staging", "install-journal.json");
            Assert.True(File.Exists(journalPath));
            var j1 = JsonSerializer.Deserialize<OmegaSchool.InstallerHelper.InstallJournal>(File.ReadAllText(journalPath))!;
            Assert.False(j1.ExistingOmegaDataDetected);
            Assert.True(j1.IsStepCompleted(OmegaSchool.InstallerHelper.InstallStep.Preflight));

            // Simulate existing PostgreSQL data dir and re-run preflight
            var dbDir = Path.Combine(dataRoot, "db");
            Directory.CreateDirectory(dbDir);
            File.WriteAllText(Path.Combine(dbDir, "PG_VERSION"), "16\n");

            var rc2 = OmegaSchool.InstallerHelper.Program.Main(
                ["preflight", "--mode", "Server", "--data-root", dataRoot, "--install-root", installRoot]);
            Assert.Equal(0, rc2);
            var j2 = JsonSerializer.Deserialize<OmegaSchool.InstallerHelper.InstallJournal>(File.ReadAllText(journalPath))!;
            Assert.True(j2.ExistingOmegaDataDetected);

            // Generate bootstrap token
            var rc3 = OmegaSchool.InstallerHelper.Program.Main(
                ["generate-bootstrap", "--data-root", dataRoot, "--install-root", installRoot]);
            Assert.Equal(0, rc3);
            var tokenPath = Path.Combine(dataRoot, "config", "bootstrap.token");
            Assert.True(File.Exists(tokenPath));
            Assert.False(string.IsNullOrWhiteSpace(File.ReadAllText(tokenPath)));

            // Rollback plan
            var rc4 = OmegaSchool.InstallerHelper.Program.Main(
                ["rollback-plan", "--data-root", dataRoot, "--install-root", installRoot]);
            Assert.Equal(0, rc4);

            // Verify manifest: missing fails with exit 3, real bundle manifest succeeds with exit 0
            var rcMissing = OmegaSchool.InstallerHelper.Program.Main(
                ["verify-manifest", "--manifest", Path.Combine(tempRoot, "missing.json"), "--data-root", dataRoot]);
            Assert.Equal(3, rcMissing);

            var realManifest = Path.Combine(ResolveRepoRoot(), "deployment", "installer", "bundle-manifest.json");
            var rcValid = OmegaSchool.InstallerHelper.Program.Main(
                ["verify-manifest", "--manifest", realManifest, "--data-root", dataRoot]);
            Assert.Equal(0, rcValid);
        }
        finally
        {
            if (Directory.Exists(tempRoot)) Directory.Delete(tempRoot, recursive: true);
        }
    }

    [Fact]
    public void Updater_Cli_ValidatesUpgrade_BlocksDowngrade_And_DetectsTamperedPayload()
    {
        var tempRoot = Path.Combine(Path.GetTempPath(), $"omega-upd-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempRoot);
        try
        {
            var payloadPath = Path.Combine(tempRoot, "omega-update.zip");
            var payloadBytes = Encoding.UTF8.GetBytes("synthetic-omega-update-payload-v1.1.0");
            File.WriteAllBytes(payloadPath, payloadBytes);
            var sha = Convert.ToHexStringLower(SHA256.HashData(payloadBytes));

            var manifestPath = Path.Combine(tempRoot, "manifest.json");
            var manifest = new OmegaSchool.Updater.UpdateManifest(
                Version: "1.1.0",
                MinCompatibleClientVersion: "1.0.0",
                Channel: "stable",
                PayloadFileName: "omega-update.zip",
                PayloadSha256: sha,
                RequiresMigration: true,
                PublishedAtUtc: DateTimeOffset.UtcNow);
            File.WriteAllText(manifestPath, JsonSerializer.Serialize(manifest));

            // Upgrade 1.0.0 -> 1.1.0 succeeds
            Assert.Equal(0, OmegaSchool.Updater.Program.Main(
                ["--manifest", manifestPath, "--current-version", "1.0.0", "--payload", payloadPath]));

            // Downgrade 1.2.0 -> 1.1.0 blocked by anti-rollback
            Assert.Equal(3, OmegaSchool.Updater.Program.Main(
                ["--manifest", manifestPath, "--current-version", "1.2.0", "--payload", payloadPath]));

            // Tampered payload rejected
            payloadBytes[0] ^= 0xFF;
            File.WriteAllBytes(payloadPath, payloadBytes);
            Assert.Equal(3, OmegaSchool.Updater.Program.Main(
                ["--manifest", manifestPath, "--current-version", "1.0.0", "--payload", payloadPath]));
        }
        finally
        {
            if (Directory.Exists(tempRoot)) Directory.Delete(tempRoot, recursive: true);
        }
    }

    [Fact]
    public async Task Recovery_Cli_VerifiesValidBundle_And_RejectsCorruptOrMissingSidecar()
    {
        var tempRoot = Path.Combine(Path.GetTempPath(), $"omega-rec-test-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempRoot);
        try
        {
            var bundlePath = Path.Combine(tempRoot, "school-20261227.obkp");
            var sidecarPath = bundlePath + ".sha256";
            var bundleBytes = Encoding.UTF8.GetBytes("synthetic-encrypted-backup-bundle");
            File.WriteAllBytes(bundlePath, bundleBytes);
            var sha = Convert.ToHexStringLower(SHA256.HashData(bundleBytes));
            File.WriteAllText(sidecarPath, $"{sha}  school-20261227.obkp\n");

            // Valid bundle passes
            Assert.Equal(0, await OmegaSchool.Recovery.Program.Main(["--bundle", bundlePath]));

            // Corrupt byte fails
            bundleBytes[5] ^= 0x01;
            File.WriteAllBytes(bundlePath, bundleBytes);
            Assert.Equal(2, await OmegaSchool.Recovery.Program.Main(["--bundle", bundlePath]));

            // Missing sidecar fails
            File.Delete(sidecarPath);
            Assert.Equal(2, await OmegaSchool.Recovery.Program.Main(["--bundle", bundlePath]));
        }
        finally
        {
            if (Directory.Exists(tempRoot)) Directory.Delete(tempRoot, recursive: true);
        }
    }

    [Fact]
    public void Updater_VerifySignature_AcceptsValid_And_RejectsTamperedWrongKeyOrMissing()
    {
        var tempRoot = Path.Combine(Path.GetTempPath(), $"omega-upd-sig-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempRoot);
        try
        {
            using var signingKey = RSA.Create(2048);
            using var wrongKey = RSA.Create(2048);
            var pubPem = signingKey.ExportSubjectPublicKeyInfoPem();
            var wrongPubPem = wrongKey.ExportSubjectPublicKeyInfoPem();

            var pubPath = Path.Combine(tempRoot, "pub.pem");
            File.WriteAllText(pubPath, pubPem);

            var payloadBytes = Encoding.UTF8.GetBytes("signed-omega-update-v1.2.0");
            var payloadPath = Path.Combine(tempRoot, "omega-update.zip");
            File.WriteAllBytes(payloadPath, payloadBytes);
            var sha = Convert.ToHexStringLower(SHA256.HashData(payloadBytes));

            var unsigned = new OmegaSchool.Updater.UpdateManifest(
                Version: "1.2.0",
                MinCompatibleClientVersion: "1.0.0",
                Channel: "stable",
                PayloadFileName: "omega-update.zip",
                PayloadSha256: sha,
                RequiresMigration: true,
                PublishedAtUtc: DateTimeOffset.UtcNow);

            // Missing signature rejected when public key is supplied
            var (missingOk, _) = OmegaSchool.Updater.UpdateManifestValidator.Validate(unsigned, "1.0.0", payloadPath, pubPem);
            Assert.False(missingOk);

            var sig = OmegaSchool.Updater.UpdateManifestValidator.SignManifest(unsigned, signingKey);
            var signed = unsigned with { SignatureBase64 = sig };

            var manifestPath = Path.Combine(tempRoot, "signed-manifest.json");
            File.WriteAllText(manifestPath, JsonSerializer.Serialize(signed));

            // Valid signature passes CLI and API
            Assert.Equal(0, OmegaSchool.Updater.Program.Main(
                ["--manifest", manifestPath, "--current-version", "1.0.0", "--payload", payloadPath, "--public-key", pubPath]));

            // Tampered version fails signature verification
            var tampered = signed with { Version = "1.2.1" };
            var (tamperedOk, _) = OmegaSchool.Updater.UpdateManifestValidator.Validate(tampered, "1.0.0", payloadPath, pubPem);
            Assert.False(tamperedOk);

            // Wrong public key fails verification
            var (wrongKeyOk, _) = OmegaSchool.Updater.UpdateManifestValidator.Validate(signed, "1.0.0", payloadPath, wrongPubPem);
            Assert.False(wrongKeyOk);
        }
        finally
        {
            if (Directory.Exists(tempRoot)) Directory.Delete(tempRoot, recursive: true);
        }
    }
}
