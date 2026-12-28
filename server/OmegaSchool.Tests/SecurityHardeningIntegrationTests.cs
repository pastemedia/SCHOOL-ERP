using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using OmegaSchool.Application.Common;
using OmegaSchool.Infrastructure.Persistence;
using OtpNet;
using Testcontainers.PostgreSql;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Integration")]
public sealed class SecurityHardeningIntegrationTests : IAsyncLifetime
{
    private PostgreSqlContainer _pg = null!;
    private WebApplicationFactory<ApiAssemblyMarker> _factory = null!;
    private HttpClient _client = null!;
    private const string BootstrapToken = "SEC_TEST_BOOTSTRAP_TOKEN_2026";
    private string _dataDir = string.Empty;

    public async Task InitializeAsync()
    {
        _dataDir = Path.Combine(Path.GetTempPath(), $"omega-sec-data-{Guid.NewGuid():N}");
        Directory.CreateDirectory(_dataDir);

        var pgMajor = DetectPgClientMajorVersion();
        _pg = new PostgreSqlBuilder($"postgres:{pgMajor}-alpine")
            .WithDatabase("omega_school_sec_test")
            .WithUsername("postgres")
            .WithPassword("postgres")
            .Build();

        await _pg.StartAsync();

        _factory = new WebApplicationFactory<ApiAssemblyMarker>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.UseSetting("ConnectionStrings:Default", _pg.GetConnectionString());
            builder.UseSetting("Omega:DataDir", _dataDir);
            builder.UseSetting("Omega:BootstrapToken", BootstrapToken);
            builder.UseSetting("Omega:AllowNonLoopbackBootstrapForTests", "true");
            builder.UseSetting("Omega:DisableBackgroundWorkers", "true");
            builder.UseSetting("Jwt:SigningKey", "SecurityHardeningIntegrationTestSigningKey_Min48Chars!");
        });

        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            await db.Database.MigrateAsync();
        }

        _client = _factory.CreateClient();
    }

    public async Task DisposeAsync()
    {
        _client.Dispose();
        await _factory.DisposeAsync();
        await _pg.DisposeAsync();
        if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true);
    }

    private static int DetectPgClientMajorVersion()
    {
        try
        {
            var psi = new System.Diagnostics.ProcessStartInfo
            {
                FileName = OperatingSystem.IsWindows() ? "pg_dump.exe" : "pg_dump",
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            psi.ArgumentList.Add("--version");
            using var proc = System.Diagnostics.Process.Start(psi);
            if (proc is null) return 16;
            var output = proc.StandardOutput.ReadToEnd();
            proc.WaitForExit(5000);
            var match = System.Text.RegularExpressions.Regex.Match(output, @"(\d+)\.\d+");
            if (match.Success && int.TryParse(match.Groups[1].Value, out var major) && major >= 14)
            {
                return major;
            }
        }
        catch { /* fallback to PostgreSQL 16 */ }
        return 16;
    }

    private void SetBearer(string token) =>
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);

    private static string ComputeTotp(string secretBase32)
    {
        var totp = new Totp(Base32Encoding.ToBytes(secretBase32));
        return totp.ComputeTotp();
    }

    private static MultipartFormDataContent BuildUploadContent(string fileName, string contentType, byte[] bytes)
    {
        var content = new MultipartFormDataContent();
        var fileContent = new ByteArrayContent(bytes);
        fileContent.Headers.ContentType = new MediaTypeHeaderValue(contentType);
        content.Add(fileContent, "file", fileName);
        content.Add(new StringContent("SecurityTest"), "ownerResourceType");
        return content;
    }

    [Fact]
    public async Task SecurityControls_MFA_RefreshReuse_DeviceRevoke_Uploads_Idempotency_AuditChain_And_RateLimit()
    {
        // 1. Security headers check
        var live = await _client.GetAsync("/api/v1/health/live");
        Assert.Equal(HttpStatusCode.OK, live.StatusCode);
        Assert.Equal("nosniff", live.Headers.GetValues("X-Content-Type-Options").Single());
        Assert.Equal("DENY", live.Headers.GetValues("X-Frame-Options").Single());
        Assert.Equal("no-referrer", live.Headers.GetValues("Referrer-Policy").Single());

        // Bootstrap admin account
        var boot = await _client.PostAsJsonAsync("/api/v1/bootstrap", new
        {
            bootstrapToken = BootstrapToken,
            schoolName = "Omega Security Test School",
            board = "BSEM",
            city = "Imphal",
            state = "Manipur",
            academicYearCode = "2026-27",
            academicYearStart = "2026-04-01",
            academicYearEnd = "2027-03-31",
            defaultLanguage = "en",
            adminFullName = "Security Admin",
            adminEmail = "secadmin@omega.test",
            adminPassword = "Password123"
        });
        boot.EnsureSuccessStatusCode();
        var bootJson = await boot.Content.ReadFromJsonAsync<JsonElement>();
        var adminToken = bootJson.GetProperty("accessToken").GetString()!;
        SetBearer(adminToken);

        // 2. TOTP MFA enroll + verify + remote enforcement
        var enrollResp = await _client.PostAsync("/api/v1/auth/mfa/enroll", content: null);
        enrollResp.EnsureSuccessStatusCode();
        var enrollJson = await enrollResp.Content.ReadFromJsonAsync<JsonElement>();
        var secretBase32 = enrollJson.GetProperty("secretBase32").GetString()!;
        Assert.False(string.IsNullOrWhiteSpace(secretBase32));
        Assert.StartsWith("otpauth://totp/OmegaSchoolERP:", enrollJson.GetProperty("otpAuthUri").GetString());
        Assert.False(string.IsNullOrWhiteSpace(enrollJson.GetProperty("qrPngBase64").GetString()));

        var verifyResp = await _client.PostAsJsonAsync("/api/v1/auth/mfa/verify", new
        {
            totpCode = ComputeTotp(secretBase32)
        });
        verifyResp.EnsureSuccessStatusCode();
        var verifyJson = await verifyResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(verifyJson.GetProperty("mfaEnabled").GetBoolean());

        // Login without TOTP fails with MFA_REQUIRED
        var noMfaLogin = await _client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            userNameOrEmail = "secadmin@omega.test",
            password = "Password123"
        });
        Assert.Equal(HttpStatusCode.Unauthorized, noMfaLogin.StatusCode);
        var noMfaBody = await noMfaLogin.Content.ReadAsStringAsync();
        Assert.Contains("MFA_REQUIRED", noMfaBody);

        // Login with wrong TOTP fails
        var badTotp = ComputeTotp(secretBase32) == "000000" ? "111111" : "000000";
        var wrongMfaLogin = await _client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            userNameOrEmail = "secadmin@omega.test",
            password = "Password123",
            totpCode = badTotp
        });
        Assert.Equal(HttpStatusCode.Unauthorized, wrongMfaLogin.StatusCode);

        // Login with valid TOTP + remote header succeeds
        using var remoteLoginReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/auth/login")
        {
            Content = JsonContent.Create(new
            {
                userNameOrEmail = "secadmin@omega.test",
                password = "Password123",
                totpCode = ComputeTotp(secretBase32)
            })
        };
        remoteLoginReq.Headers.Add("X-Omega-Remote", "1");
        var goodMfaLogin = await _client.SendAsync(remoteLoginReq);
        Assert.Equal(HttpStatusCode.OK, goodMfaLogin.StatusCode);
        var loginJson = await goodMfaLogin.Content.ReadFromJsonAsync<JsonElement>();
        var accessToken = loginJson.GetProperty("accessToken").GetString()!;
        var refreshR1 = loginJson.GetProperty("refreshToken").GetString()!;
        Assert.False(string.IsNullOrWhiteSpace(accessToken));
        Assert.False(string.IsNullOrWhiteSpace(refreshR1));

        // 3. Refresh token rotation & reuse family revocation
        var rotResp = await _client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = refreshR1 });
        Assert.Equal(HttpStatusCode.OK, rotResp.StatusCode);
        var rotJson = await rotResp.Content.ReadFromJsonAsync<JsonElement>();
        var refreshR2 = rotJson.GetProperty("refreshToken").GetString()!;
        Assert.NotEqual(refreshR1, refreshR2);

        // Replaying R1 triggers reuse detection and revokes the whole family
        var replayR1 = await _client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = refreshR1 });
        Assert.Equal(HttpStatusCode.Unauthorized, replayR1.StatusCode);
        Assert.Contains("reuse", await replayR1.Content.ReadAsStringAsync(), StringComparison.OrdinalIgnoreCase);

        // R2 (in the same family) must now be rejected too
        var useR2 = await _client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = refreshR2 });
        Assert.Equal(HttpStatusCode.Unauthorized, useR2.StatusCode);

        // 4. QR pairing single-use & device revocation
        SetBearer(rotJson.GetProperty("accessToken").GetString()!);
        var createPair = await _client.PostAsJsonAsync("/api/v1/pairing/tokens", new
        {
            endpoint = "https://127.0.0.1:54800",
            suggestedLabel = "Principal Tablet",
            validMinutes = 5
        });
        createPair.EnsureSuccessStatusCode();
        var pairJson = await createPair.Content.ReadFromJsonAsync<JsonElement>();
        var rawPairToken = pairJson.GetProperty("token").GetString()!;

        var redeem1 = await _client.PostAsJsonAsync("/api/v1/pairing/redeem", new
        {
            token = rawPairToken,
            deviceName = "Tab-01",
            platform = "android",
            appVersion = "1.0.0"
        });
        Assert.Equal(HttpStatusCode.OK, redeem1.StatusCode);
        var deviceId = (await redeem1.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("deviceId").GetGuid();

        // Second redeem of same single-use pairing token fails
        var redeem2 = await _client.PostAsJsonAsync("/api/v1/pairing/redeem", new
        {
            token = rawPairToken,
            deviceName = "Tab-02",
            platform = "android",
            appVersion = "1.0.0"
        });
        Assert.Equal(HttpStatusCode.Unauthorized, redeem2.StatusCode);

        // Login tied to paired device
        var devLogin = await _client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            userNameOrEmail = "secadmin@omega.test",
            password = "Password123",
            totpCode = ComputeTotp(secretBase32),
            deviceId
        });
        Assert.Equal(HttpStatusCode.OK, devLogin.StatusCode);
        var loginResult = await devLogin.Content.ReadFromJsonAsync<JsonElement>();
        var devRefresh = loginResult.GetProperty("refreshToken").GetString()!;

        await using (var verification = _factory.Services.CreateAsyncScope())
        {
            var store = verification.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var tokenHash = CryptoHelpers.Sha256Hex(devRefresh);
            var pairedSession = await store.RefreshSessions.SingleAsync(x => x.TokenHash == tokenHash);
            Assert.Equal(DateTimeOffset.MaxValue, pairedSession.ExpiresAtUtc);
        }
        var deviceAccess = loginResult.GetProperty("accessToken").GetString()!;
        SetBearer(deviceAccess);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/me")).StatusCode);
        SetBearer(rotJson.GetProperty("accessToken").GetString()!);

        // Revoke device
        var revokeResp = await _client.PostAsync($"/api/v1/pairing/devices/{deviceId}/revoke", content: null);
        Assert.Equal(HttpStatusCode.OK, revokeResp.StatusCode);

        SetBearer(deviceAccess);
        Assert.Equal(HttpStatusCode.Unauthorized, (await _client.GetAsync("/api/v1/me")).StatusCode);
        SetBearer(rotJson.GetProperty("accessToken").GetString()!);

        // Refresh on revoked device fails
        var revokedRefresh = await _client.PostAsJsonAsync("/api/v1/auth/refresh", new { refreshToken = devRefresh });
        Assert.Equal(HttpStatusCode.Unauthorized, revokedRefresh.StatusCode);

        Assert.Contains("DEVICE_REVOKED", await revokedRefresh.Content.ReadAsStringAsync());

        // Login on revoked device fails
        var revokedLogin = await _client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            userNameOrEmail = "secadmin@omega.test",
            password = "Password123",
            totpCode = ComputeTotp(secretBase32),
            deviceId
        });
        Assert.Equal(HttpStatusCode.Unauthorized, revokedLogin.StatusCode);

        var restore = await _client.PostAsync($"/api/v1/pairing/devices/{deviceId}/restore", null);
        Assert.Equal(HttpStatusCode.OK, restore.StatusCode);
        SetBearer(deviceAccess);
        Assert.Equal(HttpStatusCode.Unauthorized, (await _client.GetAsync("/api/v1/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await _client.PostAsJsonAsync("/api/v1/auth/refresh",
            new { refreshToken = devRefresh })).StatusCode);
        var fresh = await _client.PostAsJsonAsync("/api/v1/auth/login", new
        {
            userNameOrEmail = "secadmin@omega.test", password = "Password123",
            totpCode = ComputeTotp(secretBase32), deviceId
        });
        Assert.Equal(HttpStatusCode.OK, fresh.StatusCode);
        SetBearer((await fresh.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("accessToken").GetString()!);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/me")).StatusCode);
        SetBearer(rotJson.GetProperty("accessToken").GetString()!);

        // 5. Malicious file upload blocking & valid SHA-256 verification
        using (var exeForm = BuildUploadContent("dropper.exe", "application/octet-stream", Encoding.ASCII.GetBytes("MZ\x90\x00fake")))
        {
            var resp = await _client.PostAsync("/api/v1/attachments", exeForm);
            Assert.Equal(HttpStatusCode.UnprocessableEntity, resp.StatusCode);
        }
        using (var htmlForm = BuildUploadContent("evil.html", "text/html", Encoding.UTF8.GetBytes("<script>alert(1)</script>")))
        {
            var resp = await _client.PostAsync("/api/v1/attachments", htmlForm);
            Assert.Equal(HttpStatusCode.UnprocessableEntity, resp.StatusCode);
        }
        using (var svgForm = BuildUploadContent("xss.svg", "image/svg+xml", Encoding.UTF8.GetBytes("<svg onload=\"alert(1)\"/>")))
        {
            var resp = await _client.PostAsync("/api/v1/attachments", svgForm);
            Assert.Equal(HttpStatusCode.UnprocessableEntity, resp.StatusCode);
        }
        using (var fakePdfForm = BuildUploadContent("fake.pdf", "application/pdf", Encoding.ASCII.GetBytes("NOTAPDF")))
        {
            var resp = await _client.PostAsync("/api/v1/attachments", fakePdfForm);
            Assert.Equal(HttpStatusCode.UnprocessableEntity, resp.StatusCode);
        }

        var validPng = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D };
        using (var pngForm = BuildUploadContent("photo.png", "image/png", validPng))
        {
            var resp = await _client.PostAsync("/api/v1/attachments", pngForm);
            Assert.Equal(HttpStatusCode.Created, resp.StatusCode);
            var attJson = await resp.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal(CryptoHelpers.Sha256Hex(validPng), attJson.GetProperty("sha256").GetString());
        }

        // 6. Idempotency replay & payload mismatch conflict
        var idemPayloadA = new { title = "Security Notice A", body = "Initial body", priority = "Normal", targetType = "School" };
        using (var req1 = new HttpRequestMessage(HttpMethod.Post, "/api/v1/notices") { Content = JsonContent.Create(idemPayloadA) })
        {
            req1.Headers.Add("Idempotency-Key", "sec-idem-001");
            var resp1 = await _client.SendAsync(req1);
            Assert.Equal(HttpStatusCode.Created, resp1.StatusCode);
        }
        using (var req2 = new HttpRequestMessage(HttpMethod.Post, "/api/v1/notices") { Content = JsonContent.Create(idemPayloadA) })
        {
            req2.Headers.Add("Idempotency-Key", "sec-idem-001");
            var resp2 = await _client.SendAsync(req2);
            Assert.Equal(HttpStatusCode.Created, resp2.StatusCode);
            Assert.True(resp2.Headers.TryGetValues("X-Idempotency-Replayed", out var vals) && vals.Contains("true"));
        }
        var idemPayloadB = new { title = "Security Notice B", body = "Different body", priority = "High", targetType = "School" };
        using (var req3 = new HttpRequestMessage(HttpMethod.Post, "/api/v1/notices") { Content = JsonContent.Create(idemPayloadB) })
        {
            req3.Headers.Add("Idempotency-Key", "sec-idem-001");
            var resp3 = await _client.SendAsync(req3);
            Assert.Equal(HttpStatusCode.Conflict, resp3.StatusCode);
        }

        // 6b. Live encrypted backup & audit event listing
        var shortBkp = await _client.PostAsJsonAsync("/api/v1/backups/run", new { recoveryPassphrase = "short" });
        Assert.Equal(HttpStatusCode.UnprocessableEntity, shortBkp.StatusCode);

        var runBkp = await _client.PostAsJsonAsync("/api/v1/backups/run", new { recoveryPassphrase = "OmegaRecoveryPass2026!" });
        Assert.Equal(HttpStatusCode.Created, runBkp.StatusCode);
        var bkpJson = await runBkp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(bkpJson.GetProperty("sizeBytes").GetInt64() > 0);
        Assert.Equal(64, bkpJson.GetProperty("bundleSha256").GetString()!.Length);
        Assert.True(bkpJson.GetProperty("isVerified").GetBoolean());

        var bkpList = await _client.GetFromJsonAsync<JsonElement>("/api/v1/backups");
        Assert.True(bkpList.GetArrayLength() >= 1);

        var auditListText = await _client.GetStringAsync("/api/v1/audit-events?limit=25");
        Assert.Contains("BackupCreated", auditListText);
        Assert.Contains("MfaEnabled", auditListText);

        // 6c. Milestone 10 security audit regressions
        var adminJobResp = await _client.PostAsJsonAsync("/api/v1/reports/jobs", new { reportType = "FeeDues", format = "csv" });
        Assert.Equal(HttpStatusCode.Accepted, adminJobResp.StatusCode);
        var adminJobId = (await adminJobResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("jobId").GetGuid();

        var openCashResp = await _client.PostAsJsonAsync("/api/v1/finance/cash-sessions/open", new { openingCash = 100m });
        Assert.Equal(HttpStatusCode.Created, openCashResp.StatusCode);
        var cashSessionId = (await openCashResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var createGuardianResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Audit Guardian",
            email = "auditguardian@omega.test",
            password = "Password123",
            roles = new[] { "Guardian" }
        });
        createGuardianResp.EnsureSuccessStatusCode();

        using var guardianClient = _factory.CreateClient();
        var gLogin = await guardianClient.PostAsJsonAsync("/api/v1/auth/login", new
        {
            userNameOrEmail = "auditguardian@omega.test",
            password = "Password123"
        });
        Assert.Equal(HttpStatusCode.OK, gLogin.StatusCode);
        var gToken = (await gLogin.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("accessToken").GetString()!;
        guardianClient.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", gToken);

        using (var otherAccount = new HttpRequestMessage(HttpMethod.Post, "/api/v1/notices") { Content = JsonContent.Create(idemPayloadA) })
        {
            otherAccount.Headers.Add("Idempotency-Key", "sec-idem-001");
            Assert.Equal(HttpStatusCode.Conflict, (await guardianClient.SendAsync(otherAccount)).StatusCode);
        }
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync($"/api/v1/jobs/{adminJobId}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync($"/api/v1/jobs/{adminJobId}/download")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.PostAsJsonAsync($"/api/v1/finance/cash-sessions/{cashSessionId}/close", new { countedCash = 100m, notes = "hijack" })).StatusCode);
        using (var gUpload = BuildUploadContent("g.png", "image/png", validPng))
        {
            Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.PostAsync("/api/v1/attachments", gUpload)).StatusCode);
        }
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync("/api/v1/numbering-sequences")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync("/api/v1/templates")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync("/api/v1/teacher-assignments")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync("/api/v1/inventory/items")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await guardianClient.GetAsync("/api/v1/hostel/buildings")).StatusCode);

        // Acknowledge non-existent notice returns 404
        var missingAck = await _client.PostAsJsonAsync($"/api/v1/notices/{Guid.NewGuid()}/acknowledge", new { });
        Assert.Equal(HttpStatusCode.NotFound, missingAck.StatusCode);

        // Sync commands respect non-default sessionSlot and reject locked sessions
        Guid secYearId, secGradeId, secId, schoolId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            schoolId = (await db.Schools.FirstAsync()).Id;
            var ay = await db.AcademicYears.FirstAsync(x => x.SchoolId == schoolId);
            secYearId = ay.Id;
            var grade = new OmegaSchool.Domain.School.GradeLevel { SchoolId = schoolId, Code = "G1", Name = "Grade 1", SortOrder = 1 };
            db.GradeLevels.Add(grade);
            await db.SaveChangesAsync();
            secGradeId = grade.Id;
            var section = new OmegaSchool.Domain.School.Section { SchoolId = schoolId, AcademicYearId = secYearId, GradeLevelId = secGradeId, Name = "A" };
            db.Sections.Add(section);
            await db.SaveChangesAsync();
            secId = section.Id;
        }

        var syncAfternoon = await _client.PostAsJsonAsync("/api/v1/sync/commands", new
        {
            deviceId = Guid.NewGuid(),
            commands = new[]
            {
                new
                {
                    clientCommandId = Guid.NewGuid(),
                    commandType = "AttendanceBatch",
                    baseVersion = 0,
                    payload = new
                    {
                        sectionId = secId,
                        sessionDate = "2026-04-20",
                        academicYearId = secYearId,
                        sessionSlot = "Afternoon",
                        items = Array.Empty<object>()
                    }
                }
            }
        });
        syncAfternoon.EnsureSuccessStatusCode();
        var afternoonJson = await syncAfternoon.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Accepted", afternoonJson.GetProperty("results")[0].GetProperty("status").GetString());

        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var afternoonSession = await db.AttendanceSessions.FirstAsync(s => s.SectionId == secId && s.SessionSlot == "Afternoon");
            afternoonSession.IsLocked = true;
            await db.SaveChangesAsync();
        }

        var syncLocked = await _client.PostAsJsonAsync("/api/v1/sync/commands", new
        {
            deviceId = Guid.NewGuid(),
            commands = new[]
            {
                new
                {
                    clientCommandId = Guid.NewGuid(),
                    commandType = "AttendanceBatch",
                    baseVersion = 0,
                    payload = new
                    {
                        sectionId = secId,
                        sessionDate = "2026-04-20",
                        academicYearId = secYearId,
                        sessionSlot = "Afternoon",
                        items = Array.Empty<object>()
                    }
                }
            }
        });
        syncLocked.EnsureSuccessStatusCode();
        var lockedResult = (await syncLocked.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("results")[0];
        Assert.Equal("Conflict", lockedResult.GetProperty("status").GetString());
        Assert.Equal("SessionLocked", lockedResult.GetProperty("reason").GetString());

        // TLS cert pin matches full DER SHA-256 lowercase hex
        var (tlsCert, tlsPin) = OmegaSchool.Api.Middleware.LanTlsCertificateManager.LoadOrCreateServerCert(Path.Combine(_dataDir, "tls-test"));
        using (tlsCert)
        {
            Assert.Equal(64, tlsPin.Length);
            Assert.Equal(Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(tlsCert.RawData)), tlsPin);
        }

        // Concurrent audit writes preserve an intact hash chain
        await Task.WhenAll(Enumerable.Range(0, 8).Select(async i =>
        {
            var r = await _client.PostAsJsonAsync("/api/v1/reports/jobs", new { reportType = "FeeDues", format = "csv" });
            Assert.Equal(HttpStatusCode.Accepted, r.StatusCode);
        }));

        // 7. Audit hash-chain verification & tamper detection
        var chainOkResp = await _client.GetAsync("/api/v1/audit-events/verify-chain");
        Assert.Equal(HttpStatusCode.OK, chainOkResp.StatusCode);
        var chainOkJson = await chainOkResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(chainOkJson.GetProperty("valid").GetBoolean(), chainOkJson.GetProperty("message").GetString());
        Assert.True(chainOkJson.GetProperty("totalEvents").GetInt32() >= 10);

        Guid tamperedId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var evt = await db.AuditEvents.OrderBy(a => a.OccurredAtUtc).ThenBy(a => a.Id).FirstAsync();
            tamperedId = evt.Id;
            evt.Reason = "TAMPERED_REASON";
            await db.SaveChangesAsync();
        }

        var chainBadResp = await _client.GetAsync("/api/v1/audit-events/verify-chain");
        Assert.Equal(HttpStatusCode.OK, chainBadResp.StatusCode);
        var chainBadJson = await chainBadResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.False(chainBadJson.GetProperty("valid").GetBoolean());
        Assert.Equal(tamperedId, chainBadJson.GetProperty("brokenEventId").GetGuid());

        // 8. Rate limiting (429) on pairing/redeem (executed last to avoid starving legitimate pairing above)
        var sawTooManyRequests = false;
        for (var i = 0; i < 12; i++)
        {
            var burst = await _client.PostAsJsonAsync("/api/v1/pairing/redeem", new
            {
                token = $"invalid-token-{i}",
                deviceName = "BurstClient",
                platform = "linux",
                appVersion = "1.0.0"
            });
            if (burst.StatusCode == HttpStatusCode.TooManyRequests)
            {
                sawTooManyRequests = true;
                break;
            }
        }
        Assert.True(sawTooManyRequests, "Expected at least one 429 TooManyRequests response on /api/v1/pairing/redeem burst.");
    }
}
