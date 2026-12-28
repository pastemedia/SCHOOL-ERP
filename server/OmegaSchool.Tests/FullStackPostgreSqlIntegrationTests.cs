using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;
using OmegaSchool.Domain.Attendance;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;
using OmegaSchool.Infrastructure.Persistence.Seeding;
using OmegaSchool.Worker.Backups;
using Testcontainers.PostgreSql;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Integration")]
public sealed class FullStackPostgreSqlIntegrationTests : IAsyncLifetime
{
    private PostgreSqlContainer _pg = null!;
    private WebApplicationFactory<ApiAssemblyMarker> _factory = null!;
    private HttpClient _client = null!;
    private const string BootstrapToken = "TEST_BOOTSTRAP_SECRET_2026";
    [Fact]
    public async Task ConcurrentSchoolReads_CompleteWithoutErrors()
    {
        var (admin, _, _, _) = await BootstrapSchoolAsync();
        SetBearer(admin);
        string[] routes = ["me", "notices", "sync/changes?cursor=0", "students?pageSize=25", "chat/rooms"];
        async Task<double> Read(int index)
        {
            var watch = System.Diagnostics.Stopwatch.StartNew();
            using var response = await _client.GetAsync("/api/v1/" + routes[index % routes.Length]);
            response.EnsureSuccessStatusCode();
            Assert.NotEmpty(await response.Content.ReadAsByteArrayAsync());
            return watch.Elapsed.TotalMilliseconds;
        }
        // Keep CI short. Set OMEGA_READ_BENCHMARK=1 for a larger synthetic run.
        var full = Environment.GetEnvironmentVariable("OMEGA_READ_BENCHMARK") == "1";
        var samples = new List<double>();
        for (int batch = 0; batch <= (full ? 20 : 1); batch++)
        {
            var results = await Task.WhenAll(Enumerable.Range(0, 50).Select(Read));
            if (batch > 0) samples.AddRange(results);
        }
        samples.Sort();
        Console.WriteLine($"School reads: {samples.Count}, concurrency 50, p50 {samples[samples.Count/2]:F1} ms, p95 {samples[(int)Math.Ceiling(samples.Count*.95)-1]:F1} ms, maximum {samples.Last():F1} ms");
    }

    [Fact]
    public async Task StaffChat_RestrictsMembershipAndKeepsDirectMessagesPrivate()
    {
        var (admin, school, year, adminId) = await BootstrapSchoolAsync();
        SetBearer(admin);
        var teacher = await CreateUserAndLoginAsync("Tutor", "tutor@kvps.test", "Password123", [RoleNames.Teacher]);
        var other = await CreateUserAndLoginAsync("Clerk", "office@kvps.test", "Password123", [RoleNames.AdmissionClerk]);
        var student = await CreateUserAndLoginAsync("Pupil", "pupil@kvps.test", "Password123", [RoleNames.Student]);
        var parent = await CreateUserAndLoginAsync("Parent", "family@kvps.test", "Password123", [RoleNames.Guardian]);
        const string root = "/api/v1/chat/";
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
        var tutor = await db.Users.SingleAsync(u => u.Email == "tutor@kvps.test");
        var grade = new OmegaSchool.Domain.School.GradeLevel { SchoolId = school, Name = "Chat grade", Code = "CHAT" };
        var section = new OmegaSchool.Domain.School.Section { SchoolId = school, AcademicYearId = year, GradeLevelId = grade.Id, Name = "Chat A" };
        db.AddRange(grade, section);
        await db.SaveChangesAsync();
        var group = root + $"class-{section.Id}/messages";
        var dm = root + $"dm-{tutor.Id}/messages";
        var post = new { clientId = Guid.NewGuid(), body = "Private note" };
        Assert.Contains("Chat grade", await _client.GetStringAsync(root + "rooms"));
        (await _client.PostAsJsonAsync(dm, post)).EnsureSuccessStatusCode();
        (await _client.PostAsJsonAsync(dm, post)).EnsureSuccessStatusCode();
        SetBearer(other);
        Assert.Equal("[]", await _client.GetStringAsync(dm));
        SetBearer(student);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(root + "rooms")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync(root + "staff/messages", post)).StatusCode);
        SetBearer(teacher);
        var messages = await _client.GetFromJsonAsync<JsonElement[]>(root + $"dm-{adminId}/messages");
        var sent = Assert.Single(messages!);
        Assert.Equal(post.body, sent.GetProperty("body").GetString());
        var cursor = sent.GetProperty("id").GetGuid();
        Assert.Equal("[]", await _client.GetStringAsync(root + $"dm-{adminId}/messages?latest={cursor}"));
        Assert.Equal("[]", await _client.GetStringAsync(root + $"dm-{adminId}/messages?before={cursor}"));
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(group)).StatusCode);
        var assignment = new OmegaSchool.Domain.School.TeacherAssignment { SchoolId = school, AcademicYearId = year, SectionId = section.Id, TeacherUserId = tutor.Id };
        db.Add(assignment);
        await db.SaveChangesAsync();
        (await _client.PostAsJsonAsync(group, new { clientId = Guid.NewGuid(), body = "Class plan" })).EnsureSuccessStatusCode();
        Assert.Contains("Class plan", await _client.GetStringAsync(group));
        SetBearer(parent);
        Assert.Equal("[]", await _client.GetStringAsync(root + "rooms"));
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(dm)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(root + "staff/messages")).StatusCode);
        var guardian = new Guardian { SchoolId = school, FullName = "Parent", UserId = (await db.Users.SingleAsync(u => u.Email == "family@kvps.test")).Id };
        var child = new Student { SchoolId = school, FullName = "Child", AdmissionNumber = "CHAT01" };
        var link = new StudentGuardian { SchoolId = school, StudentId = child.Id, GuardianId = guardian.Id, CanChat = true };
        var enrol = new Enrolment { SchoolId = school, StudentId = child.Id, SectionId = section.Id, GradeLevelId = grade.Id, AcademicYearId = year };
        db.AddRange(guardian, child, link, enrol);
        await db.SaveChangesAsync();
        Assert.Single((await _client.GetFromJsonAsync<JsonElement[]>(root + "rooms"))!);
        Assert.Contains("Class plan", await _client.GetStringAsync(group));
        (await _client.PostAsJsonAsync(group, new { clientId = Guid.NewGuid(), body = "Thank you" })).EnsureSuccessStatusCode();
        SetBearer(teacher);
        (await _client.PostAsJsonAsync(root + $"class-{section.Id}/policy", new { announcementsOnly = true })).EnsureSuccessStatusCode();
        SetBearer(parent);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync(group, new { clientId = Guid.NewGuid(), body = "Reply" })).StatusCode);
        SetBearer(admin);
        var links = await _client.GetFromJsonAsync<JsonElement>("/api/v1/access/links");
        Assert.Contains("Parent", links.ToString());
        (await _client.PostAsJsonAsync($"/api/v1/access/parents/{link.Id}", new { revoked = true, reason = "Parent request" })).EnsureSuccessStatusCode();
        SetBearer(parent);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(group)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync(group, post)).StatusCode);
        SetBearer(teacher);
        Assert.Contains("Thank you", await _client.GetStringAsync(group));
        SetBearer(admin);
        (await _client.PostAsJsonAsync($"/api/v1/access/teachers/{assignment.Id}", new { action = "Unassign", reason = "Transfer" })).EnsureSuccessStatusCode();
        SetBearer(teacher);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(group)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync(group, post)).StatusCode);
    }

    [Fact]
    public async Task AccountChangesEndSessionsAndFiscalYearsCannotOverlap()
    {
        var (admin, school, _, _) = await BootstrapSchoolAsync();
        SetBearer(admin);
        var clerk = await CreateUserAndLoginAsync("Clerk", "account@kvps.test", "Password123", [RoleNames.AdmissionClerk]);
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
        var user = await db.Users.SingleAsync(u => u.Email == "account@kvps.test");
        var endpoint = $"/api/v1/access/users/{user.Id}";
        foreach(var action in new[] { "Suspend", "Restore", "Replace role", "Reset password" })
        {
            SetBearer(admin);
            (await _client.PostAsJsonAsync(endpoint, new { action, role = RoleNames.Librarian, password = "Example2026New", reason = "Office review" })).EnsureSuccessStatusCode();
            SetBearer(clerk);
            Assert.Equal(HttpStatusCode.Unauthorized, (await _client.GetAsync("/api/v1/me")).StatusCode);
        }
        SetBearer(admin);
        var period = await db.FiscalPeriods.SingleAsync(x => x.SchoolId == school);
        var next = $"/api/v1/finance/fiscal-periods/open/{period.StartDate.Year + 1}";
        (await _client.PostAsync(next, null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync(next, null)).StatusCode);
        Assert.Equal(new DateOnly(2027,4,1), OmegaSchoolDbContext.LocalDate(new DateTimeOffset(2027,3,31,18,30,0,TimeSpan.Zero), "Asia/Kolkata"));
    }

    private string _dataDir = string.Empty;

    public async Task InitializeAsync()
    {
        _dataDir = Path.Combine(Path.GetTempPath(), $"omega-int-data-{Guid.NewGuid():N}");
        Directory.CreateDirectory(_dataDir);

        var pgMajor = DetectPgClientMajorVersion();
        _pg = new PostgreSqlBuilder($"postgres:{pgMajor}-alpine")
            .WithDatabase("omega_school_test")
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
            builder.UseSetting("Jwt:SigningKey", "SuperSecretIntegrationTestSigningKey_MinimumLength48Chars!");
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

    [Fact]
    public async Task TunnelLimitsAdministrativeRoutesAndPermitsHealthProbe()
    {
        using var remote = _factory.CreateClient();
        remote.DefaultRequestHeaders.Add("CF-Ray", "test-edge");
        foreach (var route in new[] { "bootstrap", "pairing/tokens", "backups/run" })
        {
            using var blocked = await remote.PostAsJsonAsync("/api/v1/" + route, new { });
            Assert.Equal(HttpStatusCode.NotFound, blocked.StatusCode);
        }
        var readiness = await remote.GetStringAsync("/api/v1/health/ready");
        Assert.Contains("\"remote\":true", readiness);
        Assert.DoesNotContain("lastBackup", readiness);
        using var health = await remote.GetAsync("/api/v1/health/live");
        Assert.Equal(HttpStatusCode.OK, health.StatusCode);
        Assert.True(health.Headers.CacheControl?.NoStore == true);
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

    private async Task<(string AdminToken, Guid SchoolId, Guid YearId, Guid AdminUserId)> BootstrapSchoolAsync()
    {
        var resp = await _client.PostAsJsonAsync("/api/v1/bootstrap", new
        {
            bootstrapToken = BootstrapToken,
            schoolName = "Kangla Valley Public School (Test)",
            board = "BSEM",
            city = "Imphal",
            state = "Manipur",
            academicYearCode = "2026-27",
            academicYearStart = "2026-04-01",
            academicYearEnd = "2027-03-31",
            defaultLanguage = "en",
            adminFullName = "Principal Admin",
            adminEmail = "admin@kvps.test",
            adminPassword = "Password123"
        });
        resp.EnsureSuccessStatusCode();
        var doc = await resp.Content.ReadFromJsonAsync<JsonElement>();
        return (
            doc.GetProperty("accessToken").GetString()!,
            doc.GetProperty("schoolId").GetGuid(),
            doc.GetProperty("academicYearId").GetGuid(),
            doc.GetProperty("adminUserId").GetGuid());
    }

    [Fact]
    public async Task Smartboards_PrivateRevisions_And_ReceiverLifecycle()
    {
        var (admin, _, _, _) = await BootstrapSchoolAsync();
        SetBearer(admin);
        var teacher = await CreateUserAndLoginAsync("Teacher", "board@kvps.test", "Password123", [RoleNames.Teacher]);
        var student = await CreateUserAndLoginAsync("Student", "reader@kvps.test", "Password123", [RoleNames.Student]);
        const string root = "/api/v1/smartboards";
        var file = $"{root}/files/{Guid.NewGuid()}";
        var drawing = new { portrait = false, grid = true,
            images = new[] { "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=" },
            pages = new[] { new[] { new { color = 4278190080u, points = new[] { 1, 2, 3, 4 } } } } };
        var save = new { revision = 0, title = "Geometry", drawing };
        (await _client.PutAsJsonAsync(file, save)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PutAsJsonAsync(file, save)).StatusCode);
        Assert.Contains("4278190080", await _client.GetStringAsync(file));
        var display = new { room = "Lab", asset = "Panel 1" };
        var registration = await _client.PatchAsJsonAsync(root + "/displays", display);
        registration.EnsureSuccessStatusCode();
        var data = await registration.Content.ReadFromJsonAsync<JsonElement>();
        var id = data.GetProperty("id").GetGuid();
        var token = data.GetProperty("token").GetString();
        using var receiver = _factory.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await receiver.GetAsync("/board/frame")).StatusCode);
        receiver.DefaultRequestHeaders.Add("X-Board-Key", token);
        Assert.Contains("ready", await receiver.GetStringAsync("/board/frame"));
        SetBearer(student);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(root + "/files")).StatusCode);
        SetBearer(teacher);
        Assert.Equal(HttpStatusCode.NotFound, (await _client.GetAsync(file)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PatchAsJsonAsync(root + "/displays", display)).StatusCode);
        var hardware = $"{root}/displays/{id}/panel-power-on";
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PatchAsJsonAsync(hardware, new { })).StatusCode);
        SetBearer(admin);
        Assert.Equal(HttpStatusCode.NotFound, (await _client.PatchAsJsonAsync(hardware, new { })).StatusCode);
        SetBearer(teacher);
        var cast = $"{root}/cast/{id}";
        var session = Guid.NewGuid();
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PatchAsJsonAsync(cast, new { session, drawing })).StatusCode);
        SetBearer(admin);
        (await _client.PatchAsJsonAsync(cast, new { session, drawing })).EnsureSuccessStatusCode();
        Assert.Contains("iVBORw0KGgo", await receiver.GetStringAsync("/board/frame"));
        Assert.Contains("4278190080", await receiver.GetStringAsync("/board/frame"));
        (await _client.PatchAsJsonAsync(cast, new { session, heartbeat = true })).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PatchAsJsonAsync(cast, new { session = Guid.NewGuid(), drawing })).StatusCode);
        async Task Command(string cmd) =>
            (await _client.PatchAsJsonAsync($"{root}/displays/{id}/{cmd}", new { })).EnsureSuccessStatusCode();
        await Command("blank");
        Assert.Contains("blank", await receiver.GetStringAsync("/board/frame"));
        await Command("resume");
        Assert.Contains("live", await receiver.GetStringAsync("/board/frame"));
        await Command("maintenance");
        Assert.Equal(HttpStatusCode.NotFound, (await _client.PatchAsJsonAsync(cast, new { session, drawing })).StatusCode);
        var renew = await _client.PatchAsJsonAsync($"{root}/displays/{id}/renew", new { });
        renew.EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Unauthorized, (await receiver.GetAsync("/board/frame")).StatusCode);
        receiver.DefaultRequestHeaders.Remove("X-Board-Key");
        receiver.DefaultRequestHeaders.Add("X-Board-Key", (await renew.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString());
        await Command("resume");
        Assert.Contains("ready", await receiver.GetStringAsync("/board/frame"));
        await Command("revoke");
        Assert.Equal(HttpStatusCode.Unauthorized, (await receiver.GetAsync("/board/frame")).StatusCode);
        (await _client.PutAsJsonAsync(file, new { revision = 1, title = "Updated", drawing })).EnsureSuccessStatusCode();
        Assert.Contains("Geometry", await _client.GetStringAsync(file + "/history/1"));
        Assert.Equal(HttpStatusCode.Conflict, (await _client.DeleteAsync(file + "/2")).StatusCode);
        (await _client.PatchAsJsonAsync(file + "/2/archive", new { })).EnsureSuccessStatusCode();
        (await _client.PatchAsJsonAsync(file + "/3/archive", new { })).EnsureSuccessStatusCode();
        (await _client.PatchAsJsonAsync(file + "/4/archive", new { })).EnsureSuccessStatusCode();
        (await _client.DeleteAsync(file + "/5")).EnsureSuccessStatusCode();
    }

    private void SetBearer(string token) =>
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);

    private async Task<string> CreateUserAndLoginAsync(string fullName, string email, string password, string[] roles)
    {
        var create = await _client.PostAsJsonAsync("/api/v1/users", new { fullName, email, password, roles });
        create.EnsureSuccessStatusCode();
        var login = await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = email, password });
        login.EnsureSuccessStatusCode();
        var doc = await login.Content.ReadFromJsonAsync<JsonElement>();
        return doc.GetProperty("accessToken").GetString()!;
    }

    [Fact]
    public async Task EndToEnd_Bootstrap_RBAC_FinanceInvariants_Sync_BackupRestore_And_PDF()
    {
        // 1. Health & OpenAPI contract check
        var live = await _client.GetAsync("/api/v1/health/live");
        Assert.Equal(HttpStatusCode.OK, live.StatusCode);

        var openApi = await _client.GetStringAsync("/openapi/v1.json");
        Assert.Contains("/api/v1/payments", openApi);
        Assert.Contains("/api/v1/sync/commands", openApi);

        // Save snapshot artifact into packages/api_contract/openapi.v1.json if repo path exists
        var contractPath = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../packages/api_contract/openapi.v1.json"));
        if (Directory.Exists(Path.GetDirectoryName(contractPath)))
        {
            await File.WriteAllTextAsync(contractPath, openApi);
        }

        // 2. Bootstrap succeeds once, then permanently locks
        var (adminToken, schoolId, yearId, adminUserId) = await BootstrapSchoolAsync();
        var secondBootstrap = await _client.PostAsJsonAsync("/api/v1/bootstrap", new
        {
            bootstrapToken = BootstrapToken,
            schoolName = "Evil",
            board = "BSEM",
            city = "Imphal",
            state = "Manipur",
            academicYearCode = "2026-27",
            academicYearStart = "2026-04-01",
            academicYearEnd = "2027-03-31",
            defaultLanguage = "en",
            adminFullName = "X",
            adminEmail = "x@x.test",
            adminPassword = "Password123"
        });
        Assert.Equal(HttpStatusCode.Conflict, secondBootstrap.StatusCode);

        // 3. Load synthetic Manipur school fixture (multi-script names)
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var fixture = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../database/test_fixtures/synthetic_manipur_school.json"));
            var loaded = await ReferenceDataSeeder.LoadSyntheticManipurFixtureAsync(db, schoolId, yearId, adminUserId, fixture);
            Assert.True(loaded >= 4);
        }

        SetBearer(adminToken);

        // 4. Create Fee Head + Fee Plan + Invoice Run -> Double-Entry check
        var headResp = await _client.PostAsJsonAsync("/api/v1/fees/heads", new { code = "TUI", name = "Tuition Fee" });
        headResp.EnsureSuccessStatusCode();
        var headId = (await headResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var planResp = await _client.PostAsJsonAsync("/api/v1/fees/plans", new
        {
            academicYearId = yearId,
            name = "Standard Monthly Tuition",
            billingFrequency = "Monthly",
            rules = new[] { new { feeHeadId = headId, amount = 2500.00m, dueDayOfMonth = 10 } }
        });
        planResp.EnsureSuccessStatusCode();
        var planId = (await planResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        async Task CheckPreview(int expected)
        {
            var response = await _client.PostAsJsonAsync("/api/v1/fees/invoice-runs", new
            {
                academicYearId = yearId, feePlanId = planId, billingPeriod = "2026-04",
                dueDate = "2026-04-10", previewOnly = true
            });
            response.EnsureSuccessStatusCode();
            var preview = await response.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal(expected, preview.GetProperty("eligibleEnrolments").GetInt32());
            Assert.Equal(expected * 2500m, preview.GetProperty("estimatedTotal").GetDecimal());
        }
        await CheckPreview(4);
        var invRun = await _client.PostAsJsonAsync("/api/v1/fees/invoice-runs", new
        {
            academicYearId = yearId,
            feePlanId = planId,
            billingPeriod = "2026-04",
            dueDate = "2026-04-10",
            previewOnly = false
        });
        invRun.EnsureSuccessStatusCode();
        var invRunBody = await invRun.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(4, invRunBody.GetProperty("createdInvoices").GetInt32());

        await CheckPreview(0);
        // Verify duplicate invoice run creates ZERO duplicate invoices
        var invRunDup = await _client.PostAsJsonAsync("/api/v1/fees/invoice-runs", new
        {
            academicYearId = yearId,
            feePlanId = planId,
            billingPeriod = "2026-04",
            dueDate = "2026-04-10",
            previewOnly = false
        });
        Assert.Equal(0, (await invRunDup.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("createdInvoices").GetInt32());

        // 5. Record Payment with Idempotency-Key + check replay produces single receipt
        var invoices = await _client.GetFromJsonAsync<JsonElement>("/api/v1/fees/invoices");
        var firstInv = invoices[0];
        var studentAId = firstInv.GetProperty("studentId").GetGuid();
        var invoiceAId = firstInv.GetProperty("id").GetGuid();
        var studentBId = invoices[1].GetProperty("studentId").GetGuid();

        var idemKey = "pay-idem-001";
        var payPayload = new
        {
            studentId = studentAId,
            method = (int)PaymentMethod.Cash,
            amount = 1500.00m,
            idempotencyKey = idemKey,
            allocations = new[] { new { invoiceId = invoiceAId, amount = 1500.00m } }
        };
        var invalidPayment = await _client.PostAsJsonAsync("/api/v1/payments", new
        {
            payPayload.studentId, payPayload.method, payPayload.amount, payPayload.idempotencyKey,
            allocations = new[] { new { invoiceId = invoiceAId, amount = 1500.004m } }
        });
        Assert.False(invalidPayment.IsSuccessStatusCode);
        var attemptsToPay = await Task.WhenAll(Enumerable.Range(0, 2).Select(_ =>
            _client.PostAsJsonAsync("/api/v1/payments", payPayload)));
        var pay1 = Assert.Single(attemptsToPay, r => r.StatusCode == HttpStatusCode.Created);
        Assert.Single(attemptsToPay, r => r.StatusCode == HttpStatusCode.OK);
        pay1.EnsureSuccessStatusCode();
        var pay1Json = await pay1.Content.ReadFromJsonAsync<JsonElement>();
        var paymentId = pay1Json.GetProperty("paymentId").GetGuid();
        var receiptId = pay1Json.GetProperty("receiptId").GetGuid();
        var receiptNo = pay1Json.GetProperty("receiptNumber").GetString();

        var pay2 = await _client.PostAsJsonAsync("/api/v1/payments", payPayload);
        pay2.EnsureSuccessStatusCode();
        var pay2Json = await pay2.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(receiptNo, pay2Json.GetProperty("receiptNumber").GetString());
        Assert.True(pay2Json.GetProperty("replayed").GetBoolean());

        var mismatch = await _client.PostAsJsonAsync("/api/v1/payments", new {
            payPayload.studentId, payPayload.method, amount = 1m, payPayload.idempotencyKey,
            allocations = new[] { new { invoiceId = invoiceAId, amount = 1m } } });
        Assert.Equal(HttpStatusCode.Conflict, mismatch.StatusCode);
        var opened = await _client.PostAsJsonAsync("/api/v1/finance/cash-sessions/open", new { openingCash = 50m });
        opened.EnsureSuccessStatusCode();
        var drawerId = (await opened.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/finance/cash-sessions/open", new { openingCash = 50m })).StatusCode);
        var closed = await _client.PostAsJsonAsync($"/api/v1/finance/cash-sessions/{drawerId}/close", new { countedCash = 50m });
        closed.EnsureSuccessStatusCode();
        Assert.True((await closed.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("reconciliation").GetProperty("isBalanced").GetBoolean());
        var closedPayment = await _client.PostAsJsonAsync("/api/v1/payments", new {
            payPayload.studentId, payPayload.method, amount = 1m, cashSessionId = drawerId,
            allocations = new[] { new { invoiceId = invoiceAId, amount = 1m } } });
        Assert.Equal(HttpStatusCode.Conflict, closedPayment.StatusCode);

        // 6. Verify PDF receipt generation + reprint COPY audit + CR80 ID card
        var pdf1 = await _client.GetAsync($"/api/v1/receipts/{receiptId}/pdf");
        pdf1.EnsureSuccessStatusCode();
        Assert.Equal("application/pdf", pdf1.Content.Headers.ContentType?.MediaType);
        var pdf1Bytes = await pdf1.Content.ReadAsByteArrayAsync();
        Assert.True(pdf1Bytes.Length > 1000);
        Assert.Equal("%PDF", Encoding.ASCII.GetString(pdf1Bytes[..4]));

        var pdf2 = await _client.GetAsync($"/api/v1/receipts/{receiptId}/pdf");
        pdf2.EnsureSuccessStatusCode();
        Assert.Contains("COPY", pdf2.Content.Headers.ContentDisposition?.FileName ?? "");

        var idCardPdf = await _client.GetAsync($"/api/v1/students/{studentAId}/id-card/pdf");
        idCardPdf.EnsureSuccessStatusCode();
        Assert.Equal("%PDF", Encoding.ASCII.GetString((await idCardPdf.Content.ReadAsByteArrayAsync())[..4]));

        // 7. Reverse payment with mirror journal & verify Trial Balance still balanced
        var revResp = await _client.PostAsJsonAsync($"/api/v1/payments/{paymentId}/reverse", new { reason = "Duplicate entry test" });
        revResp.EnsureSuccessStatusCode();

        var tb = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tb.GetProperty("isBalanced").GetBoolean());
        Assert.Equal(tb.GetProperty("totalDebit").GetDecimal(), tb.GetProperty("totalCredit").GetDecimal());

        // 8. OWASP API Authorization Boundary Tests
        // Create Guardian linked ONLY to Student A -> requesting Student B MUST return 403
        var guardianToken = await CreateUserAndLoginAsync("Guardian A", "guardianA@kvps.test", "Password123", [RoleNames.Guardian]);
        var auditorToken = await CreateUserAndLoginAsync("External Auditor", "auditor@kvps.test", "Password123", [RoleNames.Auditor]);
        var teacherToken = await CreateUserAndLoginAsync("Teacher Unassigned", "teacher@kvps.test", "Password123", [RoleNames.Teacher]);

        var participant = await CreateUserAndLoginAsync("Participant", "poll@kvps.test", "Password123", [RoleNames.Student]);
        Guid guardianUserId;
        Guid sectionId;
        Guid enrolmentAId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            guardianUserId = (await db.Users.FirstAsync(u => u.Email == "guardianA@kvps.test")).Id;
            (await db.Students.SingleAsync(x => x.Id == studentAId)).UserId =
                (await db.Users.SingleAsync(x => x.Email == "poll@kvps.test")).Id;
            var linkA = await db.StudentGuardians.Include(l => l.Guardian).FirstAsync(l => l.StudentId == studentAId);
            linkA.Guardian!.UserId = guardianUserId;
            var enrolA = await db.Enrolments.FirstAsync(e => e.StudentId == studentAId);
            sectionId = enrolA.SectionId;
            enrolmentAId = enrolA.Id;
            await db.SaveChangesAsync();
        }

        const string polls = "/api/v1/smartboards/polls";
        var question = new { sectionId, question = "Five plus five?", choices = new[] { "10", "20" }, answer = 0 };
        SetBearer(teacherToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync(polls + "/start", question)).StatusCode);
        SetBearer(adminToken);
        var start = await _client.PostAsJsonAsync(polls + "/start", question);
        start.EnsureSuccessStatusCode();
        var pollId = (await start.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var ink = $"{polls}/{sectionId}/{pollId}/ink";
        var mark = new { action = "draw", generation = 0, key = Guid.NewGuid(), points = new[] { 0.1, 0.2 } };
        var openInk = new { action = "open", generation = 0 };
        SetBearer(participant);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PatchAsJsonAsync(ink, mark)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PatchAsJsonAsync(ink, openInk)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"{polls}/{Guid.NewGuid()}/{pollId}/ink?generation=0&after=0")).StatusCode);
        SetBearer(adminToken);
        (await _client.PatchAsJsonAsync(ink, openInk)).EnsureSuccessStatusCode();
        SetBearer(participant);
        for (var retry = 0; retry < 2; retry++) (await _client.PatchAsJsonAsync(ink, mark)).EnsureSuccessStatusCode();
        var inkResult = await _client.GetFromJsonAsync<JsonElement>(ink + "?generation=0&after=0");
        Assert.Equal(1, inkResult.GetProperty("lines").GetArrayLength());
        Assert.Empty((await _client.GetFromJsonAsync<JsonElement>(ink + "?generation=0&after=1")).GetProperty("lines").EnumerateArray());
        SetBearer(adminToken);
        (await _client.PatchAsJsonAsync(ink, new { action = "clear", generation = 0 })).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PatchAsJsonAsync(ink, mark)).StatusCode);
        SetBearer(participant);
        var result = await _client.GetStringAsync(polls + "/active");
        Assert.Contains("Five plus five?", result);
        Assert.DoesNotContain("answer", result);
        var pollResponse = new { pollId, vote = 0, raised = true };
        (await _client.PatchAsJsonAsync($"{polls}/{sectionId}", pollResponse)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PatchAsJsonAsync($"{polls}/{sectionId}", pollResponse)).StatusCode);
        Assert.Contains("\"correct\":true", await _client.GetStringAsync(polls + "/active"));
        SetBearer(adminToken);
        (await _client.DeleteAsync($"{polls}/{sectionId}/{pollId}")).EnsureSuccessStatusCode();

        var history = await _client.GetStringAsync(polls + "/history");
        Assert.Contains(pollId.ToString(), history);
        Assert.Contains("\"votes\":1", history);
        Assert.DoesNotContain("question", history);
        SetBearer(guardianToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(polls + "/history")).StatusCode);

        // Guardian A can access Student A, NOT Student B
        SetBearer(guardianToken);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync($"/api/v1/students/{studentAId}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}")).StatusCode);

        // Auditor is strictly read-only
        SetBearer(auditorToken);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/finance/trial-balance")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync("/api/v1/notices", new { title = "X", body = "Y" })).StatusCode);

        // Unassigned Teacher cannot write attendance for Section A
        SetBearer(teacherToken);
        var badAtt = await _client.PostAsJsonAsync("/api/v1/attendance/batch", new
        {
            academicYearId = yearId,
            sectionId,
            sessionDate = "2026-04-02",
            sessionSlot = "Morning",
            items = new[] { new { enrolmentId = enrolmentAId, studentId = studentAId, status = (int)AttendanceStatus.Present } }
        });
        Assert.Equal(HttpStatusCode.Forbidden, badAtt.StatusCode);

        // 9. QR Pairing single-use redemption + Offline Sync dedupe & conflict test
        SetBearer(adminToken);
        var pairGen = await _client.PostAsJsonAsync("/api/v1/pairing/tokens", new { endpoint = "https://127.0.0.1:54800", suggestedLabel = "Teacher Phone" });
        pairGen.EnsureSuccessStatusCode();
        var pairToken = (await pairGen.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("token").GetString()!;

        _client.DefaultRequestHeaders.Authorization = null;
        var pairAttempts = await Task.WhenAll(new[] { "Android", "Windows" }.Select(platform =>
            _client.PostAsJsonAsync("/api/v1/pairing/redeem", new { token = pairToken, deviceName = platform, platform, appVersion = "1.9.0" })));
        var accepted = Assert.Single(pairAttempts, r => r.IsSuccessStatusCode);
        Assert.Single(pairAttempts, r => r.StatusCode == HttpStatusCode.Unauthorized);
        var deviceId = (await accepted.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("deviceId").GetGuid();

        SetBearer(adminToken);
        var cmdId = Guid.NewGuid();
        var syncPayload = new
        {
            deviceId,
            commands = new[]
            {
                new
                {
                    clientCommandId = cmdId,
                    commandType = "AttendanceBatch",
                    baseVersion = 0L,
                    payload = new
                    {
                        academicYearId = yearId,
                        sectionId,
                        sessionDate = "2026-04-03",
                        items = new[] { new { enrolmentId = enrolmentAId, studentId = studentAId, status = (int)AttendanceStatus.Present } }
                    }
                }
            }
        };
        var s1 = await _client.PostAsJsonAsync("/api/v1/sync/commands", syncPayload);
        s1.EnsureSuccessStatusCode();
        Assert.Equal("Accepted", (await s1.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("results")[0].GetProperty("status").GetString());

        var missingSession = await _client.PostAsJsonAsync("/api/v1/sync/commands", new {
            deviceId, commands = new[] { new { clientCommandId = Guid.NewGuid(), commandType = "AttendanceBatch",
                baseVersion = 2L, payload = new { academicYearId = yearId, sectionId, sessionDate = "2026-04-08",
                    items = new[] { new { enrolmentId = enrolmentAId, studentId = studentAId, status = 0 } } } } } });
        var conflict = (await missingSession.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("results")[0];
        Assert.Equal("Conflict", conflict.GetProperty("status").GetString());
        Assert.Equal(0L, conflict.GetProperty("serverVersion").GetInt64());

        // Duplicate replay MUST return DuplicateAccepted
        var s2 = await _client.PostAsJsonAsync("/api/v1/sync/commands", syncPayload);
        Assert.Equal("DuplicateAccepted", (await s2.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("results")[0].GetProperty("status").GetString());

        // Stale baseVersion MUST return Conflict (never silent overwrite)
        var staleSyncPayload = new
        {
            deviceId,
            commands = new[]
            {
                new
                {
                    clientCommandId = Guid.NewGuid(),
                    commandType = "AttendanceBatch",
                    baseVersion = 999L,
                    payload = new
                    {
                        academicYearId = yearId,
                        sectionId,
                        sessionDate = "2026-04-03",
                        items = new[] { new { enrolmentId = enrolmentAId, studentId = studentAId, status = (int)AttendanceStatus.Absent } }
                    }
                }
            }
        };
        var sConflict = await _client.PostAsJsonAsync("/api/v1/sync/commands", staleSyncPayload);
        sConflict.EnsureSuccessStatusCode();
        Assert.Equal("Conflict", (await sConflict.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("results")[0].GetProperty("status").GetString());

        var retriedConflict = await _client.PostAsJsonAsync("/api/v1/sync/commands", staleSyncPayload);
        Assert.Equal("Conflict", (await retriedConflict.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("results")[0].GetProperty("status").GetString());
        var invalidAttendance = await _client.PostAsJsonAsync("/api/v1/attendance/batch", new
        {
            academicYearId = yearId, sectionId, sessionDate = "2026-04-03", sessionSlot = "Morning",
            items = new[] { new { enrolmentId = enrolmentAId, studentId = Guid.NewGuid(), status = 0 } }
        });
        Assert.Equal(HttpStatusCode.UnprocessableEntity, invalidAttendance.StatusCode);

        // Stale scopeHash MUST trigger fullResyncRequired
        var scopeChange = await _client.GetFromJsonAsync<JsonElement>("/api/v1/sync/changes?cursor=0&scopeHash=stale_role_hash");
        Assert.True(scopeChange.GetProperty("fullResyncRequired").GetBoolean());

        // 10. Exams: submit marks (including IsAbsent distinct from 0), Principal publish, and Report Card PDF
        Guid gradeId;
        Guid subject1Id;
        Guid subject2Id;
        Guid schemeId;
        Guid enrolmentBId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var enrolA = await db.Enrolments.FirstAsync(e => e.Id == enrolmentAId);
            gradeId = enrolA.GradeLevelId;
            var enrolB = await db.Enrolments.FirstAsync(e => e.StudentId == studentBId);
            enrolmentBId = enrolB.Id;
            var subjects = await db.Subjects.Where(s => s.SchoolId == schoolId).Take(2).ToListAsync();
            subject1Id = subjects[0].Id;
            subject2Id = subjects[1].Id;
            schemeId = (await db.GradingSchemes.FirstAsync(g => g.SchoolId == schoolId && g.IsDefault)).Id;
        }

        var certificates = await _client.GetByteArrayAsync($"/api/v1/sections/{sectionId}/enrolment-certificates/pdf");
        Assert.Equal("%PDF", Encoding.ASCII.GetString(certificates[..4]));
        var customScheme = await _client.PostAsJsonAsync("/api/v1/exams/grading-schemes", new {
            name = "Two bands", code = "TWO", board = "Test", bands = new[] {
                new { grade = "A", minPercentage = 60m }, new { grade = "B", minPercentage = 0m } } });
        customScheme.EnsureSuccessStatusCode();
        Assert.Contains("59.99", await customScheme.Content.ReadAsStringAsync());
        var examCreate = await _client.PostAsJsonAsync("/api/v1/exams", new
        {
            academicYearId = yearId,
            gradeLevelId = gradeId,
            gradingSchemeId = schemeId,
            name = "Unit Test I",
            examType = "TermExam",
            startDate = "2026-05-01",
            endDate = "2026-05-05",
            subjects = new[]
            {
                new { subjectId = subject1Id, maxMarks = 100m, passMarks = 33m },
                new { subjectId = subject2Id, maxMarks = 100m, passMarks = 33m }
            }
        });
        examCreate.EnsureSuccessStatusCode();
        var examJson = await examCreate.Content.ReadFromJsonAsync<JsonElement>();
        var examId = examJson.GetProperty("id").GetGuid();
        var examSub1Id = examJson.GetProperty("subjects")[0].GetProperty("id").GetGuid();
        var examSub2Id = examJson.GetProperty("subjects")[1].GetProperty("id").GetGuid();

        var marksSave = await _client.PostAsJsonAsync($"/api/v1/exams/{examId}/marks", new
        {
            sectionId,
            entries = new object[]
            {
                new { examSubjectId = examSub1Id, enrolmentId = enrolmentAId, studentId = studentAId, marksObtained = (decimal?)88m, isAbsent = false, isExempt = false },
                new { examSubjectId = examSub2Id, enrolmentId = enrolmentAId, studentId = studentAId, marksObtained = (decimal?)null, isAbsent = true, isExempt = false },
                new { examSubjectId = examSub1Id, enrolmentId = enrolmentBId, studentId = studentBId, marksObtained = (decimal?)0m, isAbsent = false, isExempt = false }
            }
        });
        marksSave.EnsureSuccessStatusCode();

        var reloadedMarks = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/exams/{examId}/marks?sectionId={sectionId}");
        Assert.Equal(3, reloadedMarks.GetArrayLength());
        var absentEntry = reloadedMarks.EnumerateArray().First(m => m.GetProperty("examSubjectId").GetGuid() == examSub2Id && m.GetProperty("studentId").GetGuid() == studentAId);
        Assert.True(absentEntry.GetProperty("isAbsent").GetBoolean());
        Assert.Equal(JsonValueKind.Null, absentEntry.GetProperty("marksObtained").ValueKind);
        var zeroEntry = reloadedMarks.EnumerateArray().First(m => m.GetProperty("examSubjectId").GetGuid() == examSub1Id && m.GetProperty("studentId").GetGuid() == studentBId);
        Assert.False(zeroEntry.GetProperty("isAbsent").GetBoolean());
        Assert.Equal(0m, zeroEntry.GetProperty("marksObtained").GetDecimal());

        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync($"/api/v1/results/{examId}/publish", new { })).StatusCode);
        (await _client.PostAsJsonAsync($"/api/v1/exams/{examId}/marks", new { sectionId, entries = new[] {
            new { examSubjectId = examSub2Id, enrolmentId = enrolmentBId, studentId = studentBId, isExempt = true } } })).EnsureSuccessStatusCode();
        var reviewUrl = $"/api/v1/results/{examId}/review";
        var review = await _client.GetFromJsonAsync<JsonElement>(reviewUrl);
        Assert.Equal(0, review.GetProperty("incomplete").GetInt32());
        Assert.Equal(0, review.GetProperty("missing").GetInt32());
        var version = review.GetProperty("marksVersion").GetInt64();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync($"/api/v1/exams/{examId}/marks", new {
            sectionId, entries = new[] { new { examSubjectId = examSub1Id, enrolmentId = enrolmentAId,
                studentId = studentAId, marksObtained = 76, expectedVersion = 0 } } })).StatusCode);
        var publishUrl = $"/api/v1/results/{examId}/publish";
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync(publishUrl, new { expectedMarksVersion = version - 1 })).StatusCode);
        var attempts = await Task.WhenAll(Enumerable.Range(0, 2).Select(_ =>
            _client.PostAsJsonAsync(publishUrl, new { expectedRevision = 0, expectedMarksVersion = version })));
        Assert.Single(attempts, response => response.StatusCode == HttpStatusCode.Conflict);
        var pubResp = Assert.Single(attempts, response => response.IsSuccessStatusCode);
        pubResp.EnsureSuccessStatusCode();
        var revIds = (await pubResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("publishedRevisionIds");
        Assert.True(revIds.GetArrayLength() >= 2);
        var revId = revIds[0].GetGuid();

        var rcPdf = await _client.GetAsync($"/api/v1/results/{revId}/report-card/pdf");
        rcPdf.EnsureSuccessStatusCode();
        Assert.Equal("application/pdf", rcPdf.Content.Headers.ContentType?.MediaType);
        Assert.Equal("%PDF", Encoding.ASCII.GetString((await rcPdf.Content.ReadAsByteArrayAsync())[..4]));

        foreach (var fmt in new[] { "cbse", "nep2020" })
        {
            var fmtPdf = await _client.GetAsync($"/api/v1/results/{revId}/report-card/pdf?format={fmt}");
            fmtPdf.EnsureSuccessStatusCode();
            Assert.Equal("application/pdf", fmtPdf.Content.Headers.ContentType?.MediaType);
            Assert.Equal("%PDF-", Encoding.ASCII.GetString((await fmtPdf.Content.ReadAsByteArrayAsync())[..5]));
        }

        var correction = await _client.PostAsJsonAsync(publishUrl, new { expectedRevision = 1, correctionReason = "Moderation review" });
        correction.EnsureSuccessStatusCode();
        Assert.Equal(2, (await _client.GetFromJsonAsync<JsonElement>(reviewUrl)).GetProperty("revision").GetInt32());
        var transcript = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/students/{studentAId}/transcript");
        Assert.Equal(2, Assert.Single(transcript.EnumerateArray()).GetProperty("revisionNumber").GetInt32());

        // Independent scopes emulate multiple server processes using one school database.
        await Task.WhenAll(Enumerable.Range(0, 8).Select(async index =>
        {
            using var scope = _factory.Services.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            await OmegaSchool.Infrastructure.Services.AuditService.AppendAsync(db,
                new OmegaSchool.Domain.SystemEntities.AuditEvent {
                    SchoolId = schoolId, Action = "ConcurrentTest", ResourceType = "Fixture", ResourceId = index.ToString() });
        }));
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var events = await db.AuditEvents.Where(a => a.SchoolId == schoolId).OrderBy(a => a.OccurredAtUtc).ToListAsync();
            Assert.Equal(8, events.Count(a => a.Action == "ConcurrentTest"));
            var previousHash = "GENESIS";
            foreach (var evt in events)
            {
                Assert.True(evt.VerifyHash(previousHash));
                previousHash = evt.EntryHash;
            }
        }

        // 11. Async Report Export Job (CSV) processed by BackgroundJobDispatcher
        var rptQueue = await _client.PostAsJsonAsync("/api/v1/reports/jobs", new { reportType = "StudentStrength", format = "csv" });
        Assert.Equal(HttpStatusCode.Accepted, rptQueue.StatusCode);
        var jobId = (await rptQueue.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("jobId").GetGuid();

        using (var scope = _factory.Services.CreateScope())
        {
            var dispatcher = new OmegaSchool.Worker.Jobs.BackgroundJobDispatcher(
                scope.ServiceProvider.GetRequiredService<IServiceScopeFactory>(),
                NullLogger<OmegaSchool.Worker.Jobs.BackgroundJobDispatcher>.Instance);
            Assert.True(await dispatcher.ProcessNextQueuedJobAsync(CancellationToken.None));
        }

        var jobStatus = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/jobs/{jobId}");
        Assert.Equal("Completed", jobStatus.GetProperty("status").GetString());
        var csvText = await _client.GetStringAsync($"/api/v1/jobs/{jobId}/download");
        Assert.Contains("AdmissionNumber", csvText);
        Assert.Contains("ADM-2026-00001", csvText);

        // 11b. Dashboard summary, report jobs list, concessions, cash sessions & fiscal periods read endpoints
        var summary = await _client.GetFromJsonAsync<JsonElement>("/api/v1/dashboard/summary");
        Assert.True(summary.GetProperty("activeStudents").GetInt32() >= 1);
        Assert.Equal("up", summary.GetProperty("dbStatus").GetString());

        var reportJobs = await _client.GetFromJsonAsync<JsonElement>("/api/v1/reports/jobs");
        Assert.True(reportJobs.GetArrayLength() >= 1);

        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/fees/concessions")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/finance/cash-sessions")).StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/finance/fiscal-periods")).StatusCode);

        // 12. Encrypted Backup & Disposable PostgreSQL Restore Verification
        var backupDir = Path.Combine(_dataDir, "backups");
        var backupService = new BackupRestoreService(NullLogger<BackupRestoreService>.Instance);
        var bkp = await backupService.CreateEncryptedBackupAsync(
            _pg.GetConnectionString(),
            Path.Combine(_dataDir, "files"),
            backupDir,
            "StrongSchoolRecoveryKey#2026",
            schoolId);
        Assert.True(File.Exists(bkp.BundlePath));
        Assert.True(bkp.Manifest.IsLedgerBalanced);

        // Wrong passphrase fails cleanly
        var wrongPass = await backupService.VerifyBackupByDisposableRestoreAsync(bkp.BundlePath, "WrongPassphrase123", _pg.GetConnectionString());
        Assert.False(wrongPass.Success);

        // Correct passphrase restores cleanly into disposable PostgreSQL database and matches counts & ledger
        var verified = await backupService.VerifyBackupByDisposableRestoreAsync(bkp.BundlePath, "StrongSchoolRecoveryKey#2026", _pg.GetConnectionString());
        Assert.True(verified.Success, verified.Message);
        Assert.True(verified.IsLedgerBalanced);
        var files = Path.Combine(_dataDir, "replacement-files");
        var staged = await backupService.VerifyBackupByDisposableRestoreAsync(bkp.BundlePath, "StrongSchoolRecoveryKey#2026",
            _pg.GetConnectionString(), newDatabase: "recovery_test", newFiles: files);
        Assert.True(staged.Success, staged.Message);
        Assert.Equal(bkp.Manifest.AttachmentCount, Directory.GetFiles(files).Length);
        await Assert.ThrowsAsync<ArgumentException>(() => backupService.VerifyBackupByDisposableRestoreAsync(
            bkp.BundlePath, "StrongSchoolRecoveryKey#2026", _pg.GetConnectionString(), newDatabase: "recovery_test", newFiles: files));
    }
}
