using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Inventory;
using OmegaSchool.Domain.Staff;
using OmegaSchool.Infrastructure.Persistence;
using OmegaSchool.Infrastructure.Persistence.Seeding;
using Testcontainers.PostgreSql;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Integration")]
public sealed class P1FullErpIntegrationTests : IAsyncLifetime
{
    private PostgreSqlContainer _pg = null!;
    private WebApplicationFactory<ApiAssemblyMarker> _factory = null!;
    private HttpClient _client = null!;
    private const string BootstrapToken = "P1_TEST_BOOTSTRAP_2026";
    private string _dataDir = string.Empty;

    public async Task InitializeAsync()
    {
        _dataDir = Path.Combine(Path.GetTempPath(), $"omega-p1-data-{Guid.NewGuid():N}");
        Directory.CreateDirectory(_dataDir);

        _pg = new PostgreSqlBuilder($"postgres:{DetectPgMajor()}-alpine")
            .WithDatabase("omega_p1_test")
            .WithUsername("postgres")
            .WithPassword("postgres")
            .Build();
        await _pg.StartAsync();

        _factory = new WebApplicationFactory<ApiAssemblyMarker>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.UseSetting("Omega:AlertRelay", "https://fixture.invalid/alert");
            builder.UseSetting("Omega:AlertToken", "fixture-only");
            builder.UseSetting("Omega:LocalBriefModel", "fixture-model");
            builder.ConfigureServices(services => services.AddHttpClient("school-integrations")
                .ConfigurePrimaryHttpMessageHandler(() => new IntegrationFixture()));
            builder.ConfigureServices(services => services.AddHttpClient<OmegaSchool.Api.Endpoints.RazorpayOrders>()
                .ConfigurePrimaryHttpMessageHandler(() => new ProviderFixture()));
            builder.UseSetting("ConnectionStrings:Default", _pg.GetConnectionString());
            builder.UseSetting("Omega:DataDir", _dataDir);
            builder.UseSetting("Omega:BootstrapToken", BootstrapToken);
            builder.UseSetting("Omega:AllowNonLoopbackBootstrapForTests", "true");
            builder.UseSetting("Omega:DisableBackgroundWorkers", "true");
            builder.UseSetting("Jwt:SigningKey", "P1IntegrationTestSigningKey_MinimumLength48Chars_ABC!");
        });

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
        await db.Database.MigrateAsync();

        _client = _factory.CreateClient();
    }

    public async Task DisposeAsync()
    {
        _client.Dispose();
        await _factory.DisposeAsync();
        await _pg.DisposeAsync();
        if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true);
    }

    private static int DetectPgMajor()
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
            var outStr = proc?.StandardOutput.ReadToEnd() ?? "";
            proc?.WaitForExit(5000);
            var m = System.Text.RegularExpressions.Regex.Match(outStr, @"(\d+)\.\d+");
            if (m.Success && int.TryParse(m.Groups[1].Value, out var maj) && maj >= 14) return maj;
        }
        catch { }
        return 16;
    }

    private void SetBearer(string token) =>
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);

    [Fact]
    public async Task AllP1Modules_EndToEnd_Clashes_PayrollLedger_PayslipPdf_Capacities_Rbac_And_Lms()
    {
        // Bootstrap school & load synthetic Manipur students
        var boot = await _client.PostAsJsonAsync("/api/v1/bootstrap", new
        {
            bootstrapToken = BootstrapToken,
            schoolName = "Kangla Valley P1 Test School",
            board = "BSEM",
            city = "Imphal",
            state = "Manipur",
            academicYearCode = "2026-27",
            academicYearStart = "2026-04-01",
            academicYearEnd = "2027-03-31",
            defaultLanguage = "en",
            adminFullName = "Admin Principal",
            adminEmail = "admin@p1.test",
            adminPassword = "Password123"
        });
        boot.EnsureSuccessStatusCode();
        var bootJson = await boot.Content.ReadFromJsonAsync<JsonElement>();
        var adminToken = bootJson.GetProperty("accessToken").GetString()!;
        var schoolId = bootJson.GetProperty("schoolId").GetGuid();
        var yearId = bootJson.GetProperty("academicYearId").GetGuid();
        var adminId = bootJson.GetProperty("adminUserId").GetGuid();

        Guid sectionAId, subjectId, studentAId, studentBId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var fixture = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../database/test_fixtures/synthetic_manipur_school.json"));
            await ReferenceDataSeeder.LoadSyntheticManipurFixtureAsync(db, schoolId, yearId, adminId, fixture);
            subjectId = (await db.Subjects.FirstAsync(s => s.SchoolId == schoolId)).Id;
            var students = await db.Students.Where(s => s.SchoolId == schoolId).OrderBy(s => s.AdmissionNumber).Take(2).ToListAsync();
            studentAId = students[0].Id;
            studentBId = students[1].Id;
            sectionAId = (await db.Enrolments.FirstAsync(e => e.SchoolId == schoolId && e.StudentId == studentAId && e.IsActive)).SectionId;
        }

        // Update OpenAPI snapshot with P0 + P1 endpoints
        var openApi = await _client.GetStringAsync("/openapi/v1.json");
        Assert.Contains("/api/v1/payroll/runs", openApi);
        Assert.Contains("/api/v1/library/loans/issue", openApi);
        Assert.Contains("/api/v1/hostel/allocations", openApi);
        var contractPath = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../packages/api_contract/openapi.v1.json"));
        if (Directory.Exists(Path.GetDirectoryName(contractPath)))
        {
            await File.WriteAllTextAsync(contractPath, openApi);
        }

        SetBearer(adminToken);

        // Create role-scoped Librarian & TransportClerk accounts
        var libUser = await _client.PostAsJsonAsync("/api/v1/users", new { fullName = "Librarian User", email = "lib@p1.test", password = "Password123", roles = new[] { RoleNames.Librarian } });
        libUser.EnsureSuccessStatusCode();
        var libLogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "lib@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var libToken = libLogin.GetProperty("accessToken").GetString()!;

        var trnUser = await _client.PostAsJsonAsync("/api/v1/users", new { fullName = "Transport User", email = "trn@p1.test", password = "Password123", roles = new[] { RoleNames.TransportClerk } });
        trnUser.EnsureSuccessStatusCode();
        var trnLogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "trn@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var trnToken = trnLogin.GetProperty("accessToken").GetString()!;

        // 1. Timetable: clash detection (teacher & room) + substitution
        var slot1 = await _client.PostAsJsonAsync("/api/v1/timetable/slots", new
        {
            academicYearId = yearId, sectionId = sectionAId, subjectId, teacherUserId = adminId,
            dayOfWeek = 1, periodNumber = 1, startTime = "09:00:00", endTime = "09:45:00", roomNumber = "R-101"
        });
        slot1.EnsureSuccessStatusCode();
        var slot1Id = (await slot1.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var teacherClash = await _client.PostAsJsonAsync("/api/v1/timetable/slots", new
        {
            academicYearId = yearId, sectionId = Guid.NewGuid(), subjectId, teacherUserId = adminId,
            dayOfWeek = 1, periodNumber = 1, startTime = "09:00:00", endTime = "09:45:00", roomNumber = "R-202"
        });
        Assert.Equal(HttpStatusCode.Conflict, teacherClash.StatusCode);

        var roomClash = await _client.PostAsJsonAsync("/api/v1/timetable/slots", new
        {
            academicYearId = yearId, sectionId = Guid.NewGuid(), subjectId, teacherUserId = Guid.NewGuid(),
            dayOfWeek = 1, periodNumber = 1, startTime = "09:00:00", endTime = "09:45:00", roomNumber = "R-101"
        });
        Assert.Equal(HttpStatusCode.Conflict, roomClash.StatusCode);

        var teacherUserResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Teacher One (Demo)", email = "teacher1@p1.test", password = "Password123", roles = new[] { RoleNames.Teacher }
        });
        teacherUserResp.EnsureSuccessStatusCode();
        var teacherUserId = (await teacherUserResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var subResp = await _client.PostAsJsonAsync("/api/v1/timetable/substitutions", new
        {
            timetableSlotId = slot1Id, substitutionDate = "2026-04-06", substituteTeacherUserId = teacherUserId, reason = "Sick leave"
        });
        subResp.EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/timetable/substitutions", new
        {
            timetableSlotId = slot1Id, substitutionDate = "2026-04-06", substituteTeacherUserId = teacherUserId, reason = "Duplicate"
        })).StatusCode);
        Assert.Single((await _client.GetFromJsonAsync<JsonElement>("/api/v1/timetable/substitutions")).EnumerateArray());

        // 2. HR & Double-Entry Payroll + Payslip PDF + Mirror Reversal
        var emp = await _client.PostAsJsonAsync("/api/v1/staff/employees", new
        {
            employeeCode = "EMP-001", fullName = "Meera Devi (Demo)", department = "Mathematics",
            designation = "Senior Teacher", basicMonthlySalary = 30000.00m, joinDate = "2026-04-01"
        });
        emp.EnsureSuccessStatusCode();
        var empId = (await emp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var leave = await _client.PostAsJsonAsync("/api/v1/staff/leaves", new
        {
            employeeId = empId, leaveType = "Casual", startDate = "2026-04-10", endDate = "2026-04-11", reason = "Family event"
        });
        leave.EnsureSuccessStatusCode();
        var leaveId = (await leave.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/staff/leaves/{leaveId}/decide", new { approve = true })).EnsureSuccessStatusCode();

        (await _client.PostAsJsonAsync("/api/v1/payroll/components", new { code = "DA", name = "Dearness Allowance", type = (int)SalaryComponentType.Allowance, percentageOfBasic = 10m })).EnsureSuccessStatusCode();
        (await _client.PostAsJsonAsync("/api/v1/payroll/components", new { code = "PF", name = "Provident Fund", type = (int)SalaryComponentType.Deduction, flatAmount = 1800m })).EnsureSuccessStatusCode();

        var runResp = await _client.PostAsJsonAsync("/api/v1/payroll/runs", new { payPeriodCode = "2026-04" });
        runResp.EnsureSuccessStatusCode();
        var runJson = await runResp.Content.ReadFromJsonAsync<JsonElement>();
        var runId = runJson.GetProperty("id").GetGuid();
        var slipId = runJson.GetProperty("payslips")[0].GetProperty("id").GetGuid();
        Assert.Equal(33000m, runJson.GetProperty("totalGross").GetDecimal());
        Assert.Equal(1800m, runJson.GetProperty("totalDeductions").GetDecimal());
        Assert.Equal(31200m, runJson.GetProperty("totalNet").GetDecimal());

        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync($"/api/v1/payroll/runs/{runId}/post", new { })).StatusCode);
        (await _client.PostAsJsonAsync("/api/v1/users", new { fullName = "Approver", email = "approve@p1.test", password = "Password123", roles = new[] { RoleNames.Principal } })).EnsureSuccessStatusCode();
        var approver = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "approve@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        SetBearer(approver.GetProperty("accessToken").GetString()!);
        (await _client.PostAsJsonAsync($"/api/v1/payroll/runs/{runId}/post", new { })).EnsureSuccessStatusCode();
        SetBearer(adminToken);
        var tb1 = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tb1.GetProperty("isBalanced").GetBoolean());

        var slipPdf = await _client.GetAsync($"/api/v1/payroll/payslips/{slipId}/pdf");
        slipPdf.EnsureSuccessStatusCode();
        Assert.Equal("%PDF", Encoding.ASCII.GetString((await slipPdf.Content.ReadAsByteArrayAsync())[..4]));

        var reverseUrl = $"/api/v1/payroll/runs/{runId}/reverse";
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync(reverseUrl, new { reason = " " })).StatusCode);
        var reversals = await Task.WhenAll(Enumerable.Range(0, 2).Select(_ =>
            _client.PostAsJsonAsync(reverseUrl, new { reason = "Re-run adjustment" })));
        Assert.Single(reversals, r => r.StatusCode == HttpStatusCode.OK);
        Assert.Single(reversals, r => r.StatusCode == HttpStatusCode.Conflict);
        var tb2 = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tb2.GetProperty("isBalanced").GetBoolean());

        // 3. Library (Librarian role) + RBAC isolation check
        SetBearer(libToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/finance/trial-balance")).StatusCode);
        var directory = await _client.GetFromJsonAsync<JsonElement>("/api/v1/campus/students");
        Assert.All(directory.EnumerateArray(), s => Assert.Equal(3, s.EnumerateObject().Count()));
        Assert.Contains(directory.EnumerateArray(), s => s.GetProperty("id").GetGuid() == studentAId);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/transport/assignments")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/transport/vehicles")).StatusCode);
        var titleId = (await (await _client.PostAsJsonAsync("/api/v1/library/titles", new { isbn = "978-0-123456-78-9", title = "Manipuri Grammar", author = "Demo Author" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var copyId = (await (await _client.PostAsJsonAsync("/api/v1/library/copies", new { titleId, barcode = "BK-001" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync("/api/v1/library/loans/issue",
            new { copyId, studentId = Guid.NewGuid(), dueDate = "2026-04-01" })).StatusCode);
        var loanResp = await _client.PostAsJsonAsync("/api/v1/library/loans/issue", new { copyId, studentId = studentAId, dueDate = "2026-04-01" });
        loanResp.EnsureSuccessStatusCode();
        var loanId = (await loanResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/library/loans/issue", new { copyId, studentId = studentBId, dueDate = "2026-04-15" })).StatusCode);
        var retJson = await (await _client.PostAsJsonAsync($"/api/v1/library/loans/{loanId}/return", new { finePerDay = 5m, condition = "Good" })).Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(retJson.GetProperty("fineAmount").GetDecimal() > 0m);

        // 4. Transport (TransportClerk role) + seat capacity + RBAC check
        SetBearer(trnToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/finance/trial-balance")).StatusCode);
        var routeId = (await (await _client.PostAsJsonAsync("/api/v1/transport/routes", new { code = "RT-1", name = "Lamphel Route", monthlyFee = 800m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var vehicleId = (await (await _client.PostAsJsonAsync("/api/v1/transport/vehicles", new { registrationNumber = "MN-01-DEMO-1", seatCapacity = 1, routeId })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync("/api/v1/transport/assignments", new { studentId = studentAId, vehicleId, routeId })).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/transport/assignments", new { studentId = studentBId, vehicleId, routeId })).StatusCode);

        var rides = await _client.GetFromJsonAsync<JsonElement>("/api/v1/transport/assignments");
        Assert.Contains(rides.EnumerateArray(), r => r.GetProperty("vehicleId").GetGuid() == vehicleId);

        // 5. Inventory stock ledger & negative stock guard
        SetBearer(adminToken);
        var itemId = (await (await _client.PostAsJsonAsync("/api/v1/inventory/items", new { sku = "NB-A4", name = "A4 Register", unit = "pcs", unitCost = 85m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync("/api/v1/inventory/movements", new { itemId, movementType = (int)StockMovementType.Receipt, quantity = 10m })).EnsureSuccessStatusCode();
        var issueOk = await (await _client.PostAsJsonAsync("/api/v1/inventory/movements", new { itemId, movementType = (int)StockMovementType.Issue, quantity = 4m })).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(6m, issueOk.GetProperty("balanceAfter").GetDecimal());
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync("/api/v1/inventory/movements", new { itemId, movementType = (int)StockMovementType.Issue, quantity = 10m })).StatusCode);

        var order = await _client.PostAsJsonAsync("/api/v1/inventory/purchase-requests", new { itemId, requestedQuantity = 2, reason = "Replenish" });
        order.EnsureSuccessStatusCode();
        var orderIdForStock = (await order.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var ordersForStock = await _client.GetFromJsonAsync<JsonElement>("/api/v1/inventory/purchase-requests");
        Assert.Contains(ordersForStock.EnumerateArray(), r => r.GetProperty("id").GetGuid() == orderIdForStock &&
            r.GetProperty("estimatedTotalCost").GetDecimal() == 170m);
        var approveUrl = $"/api/v1/inventory/purchase-requests/{orderIdForStock}/approve";
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsync(approveUrl, null)).StatusCode);
        SetBearer(approver.GetProperty("accessToken").GetString()!);
        (await _client.PostAsync(approveUrl, null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync(approveUrl, null)).StatusCode);

        SetBearer(adminToken);
        var receiveUrl = approveUrl.Replace("/approve", "/receive");
        (await _client.PostAsync(receiveUrl + "?quantity=1&invoice=TEST", null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsync(receiveUrl + "?quantity=2", null)).StatusCode);
        (await _client.PostAsync(receiveUrl, null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync(receiveUrl, null)).StatusCode);

        // 6. Hostel bed capacity & vacate flow
        var bldgId = (await (await _client.PostAsJsonAsync("/api/v1/hostel/buildings", new { name = "Kangla Boys Hostel", genderCategory = "Male" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var roomId = (await (await _client.PostAsJsonAsync("/api/v1/hostel/rooms", new { buildingId = bldgId, roomNumber = "101", bedCapacity = 1, monthlyFee = 3500m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync("/api/v1/hostel/allocations",
            new { roomId, studentId = studentAId, bedNumber = 0 })).StatusCode);
        var allocA = (await (await _client.PostAsJsonAsync("/api/v1/hostel/allocations", new { roomId, studentId = studentAId, bedNumber = 1 })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/hostel/allocations", new { roomId, studentId = studentBId, bedNumber = 1 })).StatusCode);
        (await _client.PostAsJsonAsync($"/api/v1/hostel/allocations/{allocA}/vacate", new { })).EnsureSuccessStatusCode();
        (await _client.PostAsJsonAsync("/api/v1/hostel/allocations", new { roomId, studentId = studentBId, bedNumber = 1 })).EnsureSuccessStatusCode();

        // 7. LMS assignment, submission, grading & Events holiday CSV import
        var assignId = (await (await _client.PostAsJsonAsync("/api/v1/lms/assignments", new { sectionId = sectionAId, subjectId, title = "Algebra Homework 1", description = "Solve Q1-Q10", dueDate = "2026-04-20", maxScore = 20m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var subId = (await (await _client.PostAsJsonAsync($"/api/v1/lms/assignments/{assignId}/submissions", new { studentId = studentAId, responseText = "Completed answers" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var graded = await (await _client.PostAsJsonAsync($"/api/v1/lms/submissions/{subId}/grade", new { score = 19m, feedback = "Excellent work" })).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Graded", graded.GetProperty("status").GetString());

        var csvContent = "Title,StartDate,EndDate,Category\nCheiraoba Holiday,2026-04-14,2026-04-14,Holiday\nSports Day,2026-11-12,2026-11-13,Activity";
        var evtImport = await _client.PostAsync("/api/v1/events/import-csv", new StringContent(csvContent, Encoding.UTF8, "text/csv"));
        evtImport.EnsureSuccessStatusCode();
        Assert.Equal(2, (await evtImport.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("importedCount").GetInt32());

        // 8. Teacher UAT checks: scoped sections, LMS submissions read, staff leave privacy, self payslips, classroom dashboard KPIs
        Guid extraSectionId;
        var gradeId = (await _client.GetFromJsonAsync<JsonElement>("/api/v1/grade-levels"))[0].GetProperty("id").GetGuid();
        var extraSecResp = await _client.PostAsJsonAsync("/api/v1/sections", new { academicYearId = yearId, gradeLevelId = gradeId, name = "Unassigned-Z", capacity = 30 });
        extraSecResp.EnsureSuccessStatusCode();
        extraSectionId = (await extraSecResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        (await _client.PostAsJsonAsync("/api/v1/teacher-assignments", new
        {
            academicYearId = yearId, sectionId = sectionAId, subjectId, teacherUserId, isClassTeacher = true
        })).EnsureSuccessStatusCode();
        var week = new Dictionary<string,object> { ["sectionId"] = sectionAId, ["roomNumber"] = "R-101",
            ["start"] = "09:00:00", ["periodMinutes"] = 45, ["periodsPerDay"] = 4, ["weeklyTarget"] = 3 };
        var previewWeek = await _client.PostAsJsonAsync("/api/v1/timetable/week", week);
        previewWeek.EnsureSuccessStatusCode();
        var proposed = (await previewWeek.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("plan");
        Assert.Equal(2, proposed.GetArrayLength());
        week["confirm"] = proposed;
        (await _client.PostAsJsonAsync("/api/v1/timetable/week", week)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/timetable/week", week)).StatusCode);


        foreach (var year in new[] { Guid.NewGuid(), yearId })
        {
            var invalid = await _client.PostAsJsonAsync("/api/v1/teacher-assignments", new
            {
                academicYearId = year, sectionId = sectionAId, subjectId, teacherUserId, isClassTeacher = false
            });
            Assert.Equal(HttpStatusCode.UnprocessableEntity, invalid.StatusCode);
        }

        var teacherEmpResp = await _client.PostAsJsonAsync("/api/v1/staff/employees", new
        {
            employeeCode = "EMP-T01", fullName = "Teacher One (Demo)", department = "Mathematics",
            designation = "Assistant Teacher", basicMonthlySalary = 25000.00m, joinDate = "2026-05-16", userId = teacherUserId
        });
        teacherEmpResp.EnsureSuccessStatusCode();
        var teacherEmpId = (await teacherEmpResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        foreach (var account in new[] { Guid.NewGuid(), teacherUserId })
        {
            var invalid = await _client.PostAsJsonAsync("/api/v1/staff/employees", new
            {
                employeeCode = "EMP-T02", fullName = "Invalid link", department = "Math",
                designation = "Teacher", basicMonthlySalary = 100m, userId = account
            });
            Assert.Equal(HttpStatusCode.UnprocessableEntity, invalid.StatusCode);
        }

        var teacherRunResp = await _client.PostAsJsonAsync("/api/v1/payroll/runs", new { payPeriodCode = "2026-05" });
        teacherRunResp.EnsureSuccessStatusCode();
        var teacherRunJson = await teacherRunResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(12903.23m, teacherRunJson.GetProperty("payslips").EnumerateArray()
            .Single(p => p.GetProperty("employeeId").GetGuid() == teacherEmpId).GetProperty("basicPay").GetDecimal());
        var teacherSlipId = teacherRunJson.GetProperty("payslips").EnumerateArray()
            .First(p => p.GetProperty("employeeId").GetGuid() == teacherEmpId)
            .GetProperty("id").GetGuid();
        var otherSlipId = teacherRunJson.GetProperty("payslips").EnumerateArray()
            .First(p => p.GetProperty("employeeId").GetGuid() == empId)
            .GetProperty("id").GetGuid();

        var teacherLogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "teacher1@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var teacherToken = teacherLogin.GetProperty("accessToken").GetString()!;
        SetBearer(teacherToken);

        // Scoped sections (only sectionAId, not Unassigned-Z)
        var teacherSections = await _client.GetFromJsonAsync<JsonElement>("/api/v1/sections");
        Assert.Contains(teacherSections.EnumerateArray(), s => s.GetProperty("id").GetGuid() == sectionAId);
        Assert.DoesNotContain(teacherSections.EnumerateArray(), s => s.GetProperty("id").GetGuid() == extraSectionId);

        // LMS submissions read (with student name & grading state)
        var lmsSubs = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/lms/assignments/{assignId}/submissions");
        Assert.Equal(1, lmsSubs.GetArrayLength());
        Assert.Equal("Graded", lmsSubs[0].GetProperty("status").GetString());
        Assert.False(string.IsNullOrWhiteSpace(lmsSubs[0].GetProperty("studentName").GetString()));

        // Staff leave privacy: cannot see other employee's leave, cannot submit for another employee
        var leavesSeen = await _client.GetFromJsonAsync<JsonElement>("/api/v1/staff/leaves");
        Assert.DoesNotContain(leavesSeen.EnumerateArray(), l => l.GetProperty("employeeId").GetGuid() == empId);
        var spoofLeave = await _client.PostAsJsonAsync("/api/v1/staff/leaves", new
        {
            employeeId = empId, leaveType = "Casual", startDate = "2026-05-01", endDate = "2026-05-02", reason = "Spoof attempt"
        });
        Assert.Equal(HttpStatusCode.Forbidden, spoofLeave.StatusCode);

        var selfLeave = await _client.PostAsJsonAsync("/api/v1/staff/leaves", new
        {
            employeeId = Guid.Empty, leaveType = "Casual", startDate = "2026-05-05", endDate = "2026-05-06", reason = "Personal"
        });
        selfLeave.EnsureSuccessStatusCode();
        var leavesAfter = await _client.GetFromJsonAsync<JsonElement>("/api/v1/staff/leaves");
        Assert.Equal(1, leavesAfter.GetArrayLength());
        Assert.Equal(teacherEmpId, leavesAfter[0].GetProperty("employeeId").GetGuid());

        // Self payslips list + own PDF allowed, colleague PDF forbidden
        var mySlips = await _client.GetFromJsonAsync<JsonElement>("/api/v1/payroll/payslips/mine");
        Assert.Equal(1, mySlips.GetArrayLength());
        Assert.Equal(teacherSlipId, mySlips[0].GetProperty("id").GetGuid());

        var ownPdf = await _client.GetAsync($"/api/v1/payroll/payslips/{teacherSlipId}/pdf");
        ownPdf.EnsureSuccessStatusCode();
        Assert.Equal("%PDF", Encoding.ASCII.GetString((await ownPdf.Content.ReadAsByteArrayAsync())[..4]));
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/payroll/payslips/{otherSlipId}/pdf")).StatusCode);

        // Classroom dashboard summary KPIs
        var dash = await _client.GetFromJsonAsync<JsonElement>("/api/v1/dashboard/summary");
        Assert.Equal(1, dash.GetProperty("assignedSectionsCount").GetInt32());
        Assert.True(dash.TryGetProperty("myTimetableSlotsCount", out _));
        Assert.True(dash.TryGetProperty("openAssignmentsCount", out _));

        // 9. Parent/Guardian UAT checks: overview, student attendance & receipts, CanViewFinance fix, scoped LMS/timetable/notices + ack persistence
        SetBearer(adminToken);

        Guid enrolAId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var enrA = await db.Enrolments.FirstAsync(e => e.SchoolId == schoolId && e.StudentId == studentAId && e.IsActive);
            enrolAId = enrA.Id;

            // Ensure studentB has an open invoice so guardian2's [] result proves CanViewFinance filtering
            var enrB = await db.Enrolments.FirstOrDefaultAsync(e => e.SchoolId == schoolId && e.StudentId == studentBId && e.IsActive);
            if (enrB is null)
            {
                enrB = new OmegaSchool.Domain.Students.Enrolment
                {
                    SchoolId = schoolId,
                    AcademicYearId = yearId,
                    GradeLevelId = gradeId,
                    SectionId = extraSectionId,
                    StudentId = studentBId,
                    RollNumber = "99",
                    IsActive = true,
                    CreatedBy = adminId,
                    UpdatedBy = adminId
                };
                db.Enrolments.Add(enrB);
                await db.SaveChangesAsync();
            }
            db.Invoices.Add(new OmegaSchool.Domain.Fees.Invoice
            {
                SchoolId = schoolId,
                AcademicYearId = yearId,
                StudentId = studentBId,
                EnrolmentId = enrB.Id,
                InvoiceNumber = "INV-TEST-GUARD2",
                BillingPeriod = "2026-04",
                IssueDate = new DateOnly(2026, 4, 1),
                DueDate = new DateOnly(2026, 4, 15),
                TotalAmount = 1500m,
                ConcessionAmount = 0m,
                PaidAmount = 0m,
                Status = OmegaSchool.Domain.Fees.InvoiceStatus.Issued,
                CreatedBy = adminId,
                UpdatedBy = adminId
            });
            await db.SaveChangesAsync();
        }

        // Attendance record for studentA in sectionA
        (await _client.PostAsJsonAsync("/api/v1/attendance/batch", new
        {
            academicYearId = yearId,
            sectionId = sectionAId,
            sessionDate = "2026-04-12",
            sessionSlot = "Morning",
            items = new[] { new { enrolmentId = enrolAId, studentId = studentAId, status = 0 } }
        })).EnsureSuccessStatusCode();

        // Create Guardian 1 (linked to studentA, CanViewFinance = true)
        var g1UserResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Guardian One (Demo)", email = "guardian1@p1.test", password = "Password123", roles = new[] { RoleNames.Guardian }
        });
        g1UserResp.EnsureSuccessStatusCode();
        var g1UserId = (await g1UserResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var g1Resp = await _client.PostAsJsonAsync("/api/v1/guardians", new { fullName = "Guardian One (Demo)", phone = "9800000001", userId = g1UserId });
        g1Resp.EnsureSuccessStatusCode();
        var g1Id = (await g1Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/guardians/{g1Id}/links", new { studentId = studentAId, relationship = "Mother", isPrimary = true, canViewAcademic = true, canViewFinance = true })).EnsureSuccessStatusCode();

        // Create Guardian 2 (linked to studentB, CanViewFinance = false)
        var g2UserResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Guardian Two (Demo)", email = "guardian2@p1.test", password = "Password123", roles = new[] { RoleNames.Guardian }
        });
        g2UserResp.EnsureSuccessStatusCode();
        var g2UserId = (await g2UserResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var g2Resp = await _client.PostAsJsonAsync("/api/v1/guardians", new { fullName = "Guardian Two (Demo)", phone = "9800000002", userId = g2UserId });
        g2Resp.EnsureSuccessStatusCode();
        var g2Id = (await g2Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/guardians/{g2Id}/links", new { studentId = studentBId, relationship = "Father", isPrimary = true, canViewAcademic = true, canViewFinance = false })).EnsureSuccessStatusCode();

        // Section-scoped notices, LMS assignment, and timetable slot in extraSectionId
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync("/api/v1/notices",
            new { title = "Expired", body = "Past", expiresAtUtc = DateTimeOffset.UtcNow.AddHours(-1) })).StatusCode);
        var secANoticeId = (await (await _client.PostAsJsonAsync("/api/v1/notices", new { title = "Section A Meeting", body = "Only for A", priority = "High", targetType = "Section", targetValue = sectionAId.ToString() })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var extraNoticeId = (await (await _client.PostAsJsonAsync("/api/v1/notices", new { title = "Section Z Meeting", body = "Only for Z", priority = "Normal", targetType = "Section", targetValue = extraSectionId.ToString() })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var extraAssignId = (await (await _client.PostAsJsonAsync("/api/v1/lms/assignments", new { sectionId = extraSectionId, subjectId, title = "Other Class HW", description = "Hidden", dueDate = "2026-04-25", maxScore = 10m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var extraSlotId = (await (await _client.PostAsJsonAsync("/api/v1/timetable/slots", new { academicYearId = yearId, sectionId = extraSectionId, subjectId, teacherUserId, dayOfWeek = 3, periodNumber = 4, startTime = "11:00:00", endTime = "11:45:00", roomNumber = "R-999" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var alertUrl = $"/api/v1/office/notices/{secANoticeId}/alerts/SMS";
        (await _client.PostAsync(alertUrl, null)).EnsureSuccessStatusCode();
        Assert.Contains("Already accepted", await (await _client.PostAsync(alertUrl, null)).Content.ReadAsStringAsync());
        Assert.Contains("Fixture priorities", await (await _client.PostAsync("/api/v1/office/brief", null)).Content.ReadAsStringAsync());

        // Log in as Guardian 1
        var g1Login = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "guardian1@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        SetBearer(g1Login.GetProperty("accessToken").GetString()!);

        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsync(alertUrl, null)).StatusCode);
        var overview = await _client.GetFromJsonAsync<JsonElement>("/api/v1/parent/overview");
        var children = overview.GetProperty("children");
        Assert.Equal(1, children.GetArrayLength());
        Assert.Equal(studentAId, children[0].GetProperty("studentId").GetGuid());
        Assert.True(children[0].GetProperty("canViewFinance").GetBoolean());
        Assert.True(children[0].GetProperty("attendanceTotal").GetInt32() >= 1);

        var stuAAtt = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/students/{studentAId}/attendance");
        Assert.True(stuAAtt.GetProperty("records").GetArrayLength() >= 1);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}/attendance")).StatusCode);

        var stuARec = await _client.GetAsync($"/api/v1/students/{studentAId}/receipts");
        stuARec.EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}/receipts")).StatusCode);

        var g1Assigns = await _client.GetFromJsonAsync<JsonElement>("/api/v1/lms/assignments");
        Assert.Contains(g1Assigns.EnumerateArray(), a => a.GetProperty("id").GetGuid() == assignId);
        Assert.DoesNotContain(g1Assigns.EnumerateArray(), a => a.GetProperty("id").GetGuid() == extraAssignId);

        var g1Slots = await _client.GetFromJsonAsync<JsonElement>("/api/v1/timetable/slots");
        Assert.DoesNotContain(g1Slots.EnumerateArray(), s => s.GetProperty("id").GetGuid() == extraSlotId);

        var g1NoticesBefore = await _client.GetFromJsonAsync<JsonElement>("/api/v1/notices");
        var secANotice = g1NoticesBefore.EnumerateArray().FirstOrDefault(n => n.GetProperty("id").GetGuid() == secANoticeId);
        Assert.Equal(JsonValueKind.Object, secANotice.ValueKind);
        Assert.False(secANotice.GetProperty("isAcknowledgedByMe").GetBoolean());
        Assert.DoesNotContain(g1NoticesBefore.EnumerateArray(), n => n.GetProperty("id").GetGuid() == extraNoticeId);

        Assert.Equal(HttpStatusCode.NotFound, (await _client.PostAsJsonAsync($"/api/v1/notices/{extraNoticeId}/acknowledge", new { })).StatusCode);
        var acknowledgements = await Task.WhenAll(Enumerable.Range(0, 2).Select(_ =>
            _client.PostAsJsonAsync($"/api/v1/notices/{secANoticeId}/acknowledge", new { })));
        Assert.All(acknowledgements, response => response.EnsureSuccessStatusCode());
        var baselineNotices = (await _client.GetFromJsonAsync<JsonElement>("/api/v1/sync/baseline")).GetProperty("notices");
        Assert.Contains(baselineNotices.EnumerateArray(), n => n.GetProperty("id").GetGuid() == secANoticeId);
        Assert.DoesNotContain(baselineNotices.EnumerateArray(), n => n.GetProperty("id").GetGuid() == extraNoticeId);
        var g1NoticesAfter = await _client.GetFromJsonAsync<JsonElement>("/api/v1/notices");
        Assert.True(g1NoticesAfter.EnumerateArray().First(n => n.GetProperty("id").GetGuid() == secANoticeId).GetProperty("isAcknowledgedByMe").GetBoolean());

        // Log in as Guardian 2 (CanViewFinance = false)
        var g2Login = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "guardian2@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        SetBearer(g2Login.GetProperty("accessToken").GetString()!);

        var g2Invoices = await _client.GetFromJsonAsync<JsonElement>("/api/v1/fees/invoices");
        Assert.Equal(0, g2Invoices.GetArrayLength());
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}/receipts")).StatusCode);

        // 10. Milestone 11 — Bug fixes, service-scoped billing (Hostel/Bus/Ad-hoc), attachment download, Question Papers & Assessments
        SetBearer(adminToken);

        // 10a. GET /students without pageSize returns 200; malformed query param returns 400 (never 500)
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/students")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await _client.GetAsync("/api/v1/students?pageSize=abc")).StatusCode);

        // 10b. Upload & download attachment + QuestionPaper confidentiality gate
        var samplePdf = "%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n"u8.ToArray();
        Guid qpAttId;
        using (var form = new MultipartFormDataContent())
        {
            var fc = new ByteArrayContent(samplePdf);
            fc.Headers.ContentType = new System.Net.Http.Headers.MediaTypeHeaderValue("application/pdf");
            form.Add(fc, "file", "secret-qp.pdf");
            form.Add(new StringContent("QuestionPaper"), "ownerResourceType");
            var up = await _client.PostAsync("/api/v1/attachments", form);
            Assert.Equal(HttpStatusCode.Created, up.StatusCode);
            qpAttId = (await up.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        }
        var dlAdmin = await _client.GetByteArrayAsync($"/api/v1/attachments/{qpAttId}");
        Assert.Equal(samplePdf, dlAdmin);

        var g1Relogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "guardian1@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var g1Tok = g1Relogin.GetProperty("accessToken").GetString()!;

        SetBearer(g1Tok);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/attachments/{qpAttId}")).StatusCode);

        // 10c. Assignment-scoped Hostel & Transport billing + Per-student Ad-hoc invoice
        SetBearer(adminToken);
        var hstRun = await (await _client.PostAsJsonAsync("/api/v1/fees/hostel-invoice-runs", new
        {
            academicYearId = yearId,
            billingPeriod = "2026-04-HST",
            dueDate = "2026-04-15"
        })).Content.ReadFromJsonAsync<JsonElement>();
        // Only studentBId is actively allocated in Hostel (studentAId vacated in section 6)
        Assert.Equal(1, hstRun.GetProperty("createdInvoices").GetInt32());
        Assert.Equal(3500m, hstRun.GetProperty("totalPosted").GetDecimal());

        var trnRun = await (await _client.PostAsJsonAsync("/api/v1/fees/transport-invoice-runs", new
        {
            academicYearId = yearId,
            billingPeriod = "2026-04-TRN",
            dueDate = "2026-04-15"
        })).Content.ReadFromJsonAsync<JsonElement>();
        // Only studentAId is actively assigned to Transport (RT-1, 800/mo)
        Assert.Equal(1, trnRun.GetProperty("createdInvoices").GetInt32());
        Assert.Equal(800m, trnRun.GetProperty("totalPosted").GetDecimal());

        var miscHeadId = (await (await _client.PostAsJsonAsync("/api/v1/fees/heads", new { code = "MISC", name = "Misc Charge" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var adhocResp = await _client.PostAsJsonAsync("/api/v1/fees/invoices/ad-hoc", new
        {
            studentId = studentAId,
            academicYearId = yearId,
            feeHeadId = miscHeadId,
            billingPeriod = "2026-ADHOC-1",
            amount = 750m,
            dueDate = "2026-04-20",
            description = "Lab Coat Fee"
        });
        Assert.Equal(HttpStatusCode.Created, adhocResp.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/fees/invoices/ad-hoc", new
        {
            studentId = studentAId,
            academicYearId = yearId,
            feeHeadId = miscHeadId,
            billingPeriod = "2026-ADHOC-1",
            amount = 750m,
            dueDate = "2026-04-20"
        })).StatusCode);

        var tbFinal = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tbFinal.GetProperty("isBalanced").GetBoolean());

        // 10d. Question Papers lifecycle & PDF generation
        Guid qpGradeId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            qpGradeId = (await db.Enrolments.FirstAsync(e => e.SchoolId == schoolId && e.StudentId == studentAId && e.IsActive)).GradeLevelId;
        }
        var qpCreate = await _client.PostAsJsonAsync("/api/v1/question-papers", new
        {
            academicYearId = yearId,
            gradeLevelId = qpGradeId,
            subjectId,
            title = "Mid-Term Mathematics",
            setLabel = "Set A",
            durationMinutes = 120,
            maxMarks = 50m,
            instructions = "Show all steps.",
            questionsJson = JsonSerializer.Serialize(new[]
            {
                new { number = 1, prompt = "Solve 2x + 3 = 11.", marks = 5m, options = new[] { "2", "4", "6", "8" } }
            })
        });
        Assert.Equal(HttpStatusCode.Created, qpCreate.StatusCode);
        var qpId = (await qpCreate.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        SetBearer(g1Tok);
        Assert.Equal(0, (await _client.GetFromJsonAsync<JsonElement>("/api/v1/question-papers")).GetArrayLength());
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/question-papers/{qpId}/pdf")).StatusCode);

        SetBearer(adminToken);
        var staffQpPdf = await _client.GetByteArrayAsync($"/api/v1/question-papers/{qpId}/pdf");
        Assert.Equal("%PDF-"u8.ToArray(), staffQpPdf[..5]);

        (await _client.PostAsJsonAsync($"/api/v1/question-papers/{qpId}/approve", new { releaseToStudents = true })).EnsureSuccessStatusCode();
        SetBearer(g1Tok);
        Assert.Single((await _client.GetFromJsonAsync<JsonElement>("/api/v1/question-papers")).EnumerateArray());
        var g1QpPdf = await _client.GetByteArrayAsync($"/api/v1/question-papers/{qpId}/pdf");
        Assert.Equal("%PDF-"u8.ToArray(), g1QpPdf[..5]);

        SetBearer(adminToken);
        var draft = await _client.PostAsJsonAsync("/api/v1/lms/courses", new { sectionId = sectionAId, subjectId, title = "Hosted course" });
        draft.EnsureSuccessStatusCode();
        var draftId = (await draft.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var importUrl = $"/api/v1/lms/courses/{draftId}/scorm";
        var package = new {
            manifest = "<manifest><organizations><organization><item identifierref='a'><title>Unit 1</title></item></organization></organizations><resources><resource identifier='a' href='start.html'/></resources></manifest>",
            folder = "https://example.org/course/"
        };
        (await _client.PostAsJsonAsync(importUrl, package)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync(importUrl, package)).StatusCode);
        var courseResponse = await _client.PostAsJsonAsync("/api/v1/lms/courses", new { sectionId = sectionAId, subjectId, title = "Foundations" });
        courseResponse.EnsureSuccessStatusCode();
        var courseId = (await courseResponse.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var lessonsUrl = $"/api/v1/lms/courses/{courseId}/lessons";
        async Task<Guid> AddLesson(string title)
        {
            var added = await _client.PostAsJsonAsync(lessonsUrl, new
            {
                title, content = "Lesson content", competency = "Arithmetic", requiresPrevious = true, resourceUrl = "https://example.org/material"
            });
            added.EnsureSuccessStatusCode();
            return (await added.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        }
        var firstLesson = await AddLesson("Numbers");
        var nextLesson = await AddLesson("Addition");
        var familyCourses = $"/api/v1/lms/courses?studentId={studentAId}";
        SetBearer(g1Tok);
        Assert.Empty((await _client.GetFromJsonAsync<JsonElement>(familyCourses)).EnumerateArray());
        SetBearer(adminToken);
        (await _client.PostAsync($"/api/v1/lms/courses/{courseId}/publish", null)).EnsureSuccessStatusCode();
        SetBearer(g1Tok);
        var lessonList = (await _client.GetFromJsonAsync<JsonElement>(familyCourses))[0].GetProperty("lessons");
        Assert.True(lessonList[1].GetProperty("locked").GetBoolean());
        Assert.DoesNotContain("Lesson content", lessonList[1].ToString());
        Task<HttpResponseMessage> Complete(Guid lesson) => _client.PostAsync($"/api/v1/lms/lessons/{lesson}/complete/{studentAId}", null);
        Assert.Equal(HttpStatusCode.Conflict, (await Complete(nextLesson)).StatusCode);
        (await Complete(firstLesson)).EnsureSuccessStatusCode();
        (await Complete(firstLesson)).EnsureSuccessStatusCode();
        (await Complete(nextLesson)).EnsureSuccessStatusCode();
        var progress = (await _client.GetFromJsonAsync<JsonElement>(familyCourses))[0].GetProperty("lessons");
        Assert.Equal(1, progress[0].GetProperty("completions").GetInt32());
        Assert.False(progress[1].GetProperty("locked").GetBoolean());
        SetBearer(g2Login.GetProperty("accessToken").GetString()!);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(familyCourses)).StatusCode);

        // 10e. Assessments & Quizzes lifecycle (answer key stripped, server-side auto-grade, teacher override)
        SetBearer(adminToken);
        var asmResp = await _client.PostAsJsonAsync("/api/v1/assessments", new
        {
            academicYearId = yearId,
            sectionId = sectionAId,
            subjectId,
            title = "Chapter 1 MCQ Quiz",
            assessmentType = "Quiz",
            maxScore = 10m,
            weightagePercent = 10m,
            questions = new[]
            {
                new { number = 1, prompt = "2+2?", options = new[] { "3", "4" }, correctOptionIndex = 1, marks = 5m },
                new { number = 2, prompt = "3+3?", options = new[] { "5", "6" }, correctOptionIndex = 1, marks = 5m }
            }
        });
        Assert.Equal(HttpStatusCode.Created, asmResp.StatusCode);
        var asmId = (await asmResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/assessments/{asmId}/publish", new { })).EnsureSuccessStatusCode();

        SetBearer(g1Tok);
        var g1Asms = await _client.GetFromJsonAsync<JsonElement>("/api/v1/assessments");
        var quiz = g1Asms.EnumerateArray().First(a => a.GetProperty("id").GetGuid() == asmId);
        Assert.DoesNotContain("correctOptionIndex", quiz.GetProperty("questionsJson").GetString()!, StringComparison.OrdinalIgnoreCase);

        var invalidChoice = await _client.PostAsJsonAsync($"/api/v1/assessments/{asmId}/submit", new
        {
            studentId = studentAId, answers = new[] { new { number = 1, selectedOptionIndex = 9 } }
        });
        Assert.Equal(HttpStatusCode.UnprocessableEntity, invalidChoice.StatusCode);
        var submitResp = await _client.PostAsJsonAsync($"/api/v1/assessments/{asmId}/submit", new
        {
            studentId = studentAId,
            answers = new[]
            {
                new { number = 1, selectedOptionIndex = 1, textAnswer = (string?)null },
                new { number = 2, selectedOptionIndex = 0, textAnswer = (string?)null }
            }
        });
        Assert.Equal(HttpStatusCode.Created, submitResp.StatusCode);
        var attemptJson = await submitResp.Content.ReadFromJsonAsync<JsonElement>();
        var attemptId = attemptJson.GetProperty("id").GetGuid();
        Assert.Equal(5m, attemptJson.GetProperty("autoScore").GetDecimal());
        Assert.Equal(5m, attemptJson.GetProperty("finalScore").GetDecimal());
        Assert.Equal("Graded", attemptJson.GetProperty("status").GetString());

        SetBearer(adminToken);
        var attemptsList = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/assessments/{asmId}/attempts");
        Assert.Single(attemptsList.EnumerateArray());
        var overrideResp = await _client.PostAsJsonAsync($"/api/v1/assessments/attempts/{attemptId}/grade", new { finalScore = 7.5m, feedback = "Bonus for step clarity" });
        overrideResp.EnsureSuccessStatusCode();
        Assert.Equal(7.5m, (await overrideResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("finalScore").GetDecimal());

        // ============================================================
        // 11. Milestone 12 — Tally XML, UDISE+/APAAR, Online Payment Gateway (UPI/Razorpay), Biometric Import & CBSE/NEP-2020 HPC PDFs
        // ============================================================

        SetBearer(g1Tok);
        var bookUrl = $"/api/v1/lms/gradebook/{studentAId}";
        var book = await _client.GetFromJsonAsync<JsonElement>(bookUrl);
        Assert.Contains(book.EnumerateArray(), r => r.GetProperty("feedback").GetString() == "Bonus for step clarity" && r.GetProperty("score").GetDecimal() == 7.5m);
        Assert.Contains(book.EnumerateArray(), r => r.GetProperty("feedback").GetString() == "Excellent work");
        SetBearer(g2Login.GetProperty("accessToken").GetString()!);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync(bookUrl)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentAId}/transcript")).StatusCode);

        SetBearer(g1Tok);
        using (var homework = new MultipartFormDataContent())
        {
            var pdf = new ByteArrayContent(samplePdf);
            pdf.Headers.ContentType = new MediaTypeHeaderValue("application/pdf");
            homework.Add(pdf, "file", "response.pdf");
            homework.Add(new StringContent("HomeworkResponse"), "ownerResourceType");
            var upload = await _client.PostAsync("/api/v1/attachments", homework);
            upload.EnsureSuccessStatusCode();
            var fileId = (await upload.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
            var response = await _client.PostAsJsonAsync($"/api/v1/lms/assignments/{assignId}/submissions",
                new { studentId = studentAId, responseText = "Additional work", attachmentId = fileId });
            response.EnsureSuccessStatusCode();
            Assert.Equal(samplePdf, await _client.GetByteArrayAsync($"/api/v1/attachments/{fileId}"));
            SetBearer(g2Login.GetProperty("accessToken").GetString()!);
            Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/attachments/{fileId}")).StatusCode);
        }

        // 11a. Tally XML export (staff allowed, balanced signed vouchers, Guardian forbidden)
        SetBearer(g1Tok);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/finance/exports/tally-xml")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/exports/udise-students")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/exports/apaar-roster")).StatusCode);

        SetBearer(adminToken);
        var tallyXml = await _client.GetStringAsync("/api/v1/finance/exports/tally-xml");
        var tallyDoc = System.Xml.Linq.XDocument.Parse(tallyXml);
        Assert.Equal("ENVELOPE", tallyDoc.Root!.Name.LocalName);
        Assert.Contains("VOUCHER", tallyXml);
        Assert.Contains("Cash-in-Hand", tallyXml);

        // 11b. UDISE+ / APAAR compliance summary & formula-safe CSV exports
        var compSummary = await _client.GetFromJsonAsync<JsonElement>("/api/v1/exports/compliance-summary");
        Assert.True(compSummary.GetProperty("totalActiveStudents").GetInt32() >= 2);
        var udiseCsv = await _client.GetStringAsync("/api/v1/exports/udise-students");
        Assert.StartsWith("UDISE_Code,Academic_Year,Admission_Number", udiseCsv);
        Assert.Contains("APAAR_ID", udiseCsv);
        var apaarCsv = await _client.GetStringAsync("/api/v1/exports/apaar-roster");
        Assert.StartsWith("UDISE_Code,Admission_Number,Student_Name", apaarCsv);
        Assert.Contains("APAAR_Status,Consent_Granted", apaarCsv);

        // 11c. Payment Gateway config (secrets never exposed), Online Order creation (UPI QR), signed Razorpay webhook & idempotent reconciliation
        const string razorpayWebhookSecret = "whsec_m12_test_secret_98765";
        var gwPut = await _client.PutAsJsonAsync("/api/v1/fees/gateway-config", new
        {
            provider = "Razorpay",
            merchantId = "rzp_test_omega",
            upiVpa = "omega.school@okaxis",
            payeeName = "Omega Test School",
            apiSecret = "rzp_api_secret_xyz",
            webhookSecret = razorpayWebhookSecret,
            isEnabled = true,
            isLiveMode = false
        });
        gwPut.EnsureSuccessStatusCode();
        var gwGetText = await _client.GetStringAsync("/api/v1/fees/gateway-config");
        Assert.DoesNotContain(razorpayWebhookSecret, gwGetText);
        Assert.DoesNotContain("rzp_api_secret_xyz", gwGetText);
        Assert.Contains("hasWebhookSecret\":true", gwGetText.Replace(" ", ""));

        // Create two open ad-hoc invoices for gateway tests (webhook + manual UTR reconcile)
        var feeHeads = await _client.GetFromJsonAsync<JsonElement>("/api/v1/fees/heads");
        var firstHeadId = feeHeads[0].GetProperty("id").GetGuid();
        var inv1Resp = await _client.PostAsJsonAsync("/api/v1/fees/invoices/ad-hoc", new
        {
            studentId = studentAId,
            academicYearId = yearId,
            feeHeadId = firstHeadId,
            billingPeriod = "2026-PG-WH",
            amount = 1500m,
            dueDate = "2026-06-30",
            description = "Online Webhook Test Fee"
        });
        Assert.Equal(HttpStatusCode.Created, inv1Resp.StatusCode);
        var inv1Id = (await inv1Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var inv2Resp = await _client.PostAsJsonAsync("/api/v1/fees/invoices/ad-hoc", new
        {
            studentId = studentAId,
            academicYearId = yearId,
            feeHeadId = firstHeadId,
            billingPeriod = "2026-PG-UTR",
            amount = 750m,
            dueDate = "2026-06-30",
            description = "Online UTR Reconcile Test Fee"
        });
        Assert.Equal(HttpStatusCode.Created, inv2Resp.StatusCode);
        var inv2Id = (await inv2Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var order1Resp = await _client.PostAsJsonAsync("/api/v1/fees/online-orders", new { studentId = studentAId, invoiceId = inv1Id, provider = "Razorpay" });
        Assert.Equal(HttpStatusCode.Created, order1Resp.StatusCode);
        var order1Json = await order1Resp.Content.ReadFromJsonAsync<JsonElement>();
        var order1ProviderId = order1Json.GetProperty("providerOrderId").GetString()!;
        Assert.Equal("order_testverified", order1ProviderId);
        Assert.Equal(JsonValueKind.Null, order1Json.GetProperty("upiIntentUri").ValueKind);

        // Signed webhook payload
        var webhookPayload = JsonSerializer.Serialize(new
        {
            @event = "payment.captured",
            payload = new
            {
                payment = new
                {
                    entity = new
                    {
                        id = "pay_rzp_m12_001",
                        order_id = order1ProviderId,
                        currency = "INR", amount = 150000L
                    }
                }
            }
        });
        var goodSig = Convert.ToHexStringLower(System.Security.Cryptography.HMACSHA256.HashData(
            System.Text.Encoding.UTF8.GetBytes(razorpayWebhookSecret),
            System.Text.Encoding.UTF8.GetBytes(webhookPayload)));

        // Unauthenticated client for anonymous webhook check
        using var anonClient = _factory.CreateClient();
        using var badWhReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/fees/webhooks/razorpay")
        {
            Content = new StringContent(webhookPayload, System.Text.Encoding.UTF8, "application/json")
        };
        badWhReq.Headers.Add("X-Razorpay-Signature", "deadbeef");
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonClient.SendAsync(badWhReq)).StatusCode);

        using var goodWhReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/fees/webhooks/razorpay")
        {
            Content = new StringContent(webhookPayload, System.Text.Encoding.UTF8, "application/json")
        };
        goodWhReq.Headers.Add("X-Razorpay-Signature", goodSig);
        var goodWhResp = await anonClient.SendAsync(goodWhReq);
        goodWhResp.EnsureSuccessStatusCode();
        var goodWhJson = await goodWhResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("reconciled", goodWhJson.GetProperty("status").GetString());
        Assert.Equal(1500m, goodWhJson.GetProperty("amount").GetDecimal());

        async Task<bool> VerifyProvider()
        {
            var id = order1Json.GetProperty("id").GetGuid();
            var check = await _client.PostAsync($"/api/v1/fees/online-orders/{id}/verify", null);
            check.EnsureSuccessStatusCode();
            var result = await check.Content.ReadFromJsonAsync<JsonElement>();
            Assert.Equal("Sandbox", result.GetProperty("mode").GetString());
            return result.GetProperty("matches").GetBoolean();
        }
        Assert.True(await VerifyProvider());

        // Duplicate webhook replay must be idempotent
        using var replayWhReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/fees/webhooks/razorpay")
        {
            Content = new StringContent(webhookPayload, System.Text.Encoding.UTF8, "application/json")
        };
        replayWhReq.Headers.Add("X-Razorpay-Signature", goodSig);
        var replayJson = await (await anonClient.SendAsync(replayWhReq)).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("already_reconciled", replayJson.GetProperty("status").GetString());

        var refundResponse = await _client.PostAsJsonAsync("/api/v1/fees/refunds", new {
            paymentId = goodWhJson.GetProperty("paymentId").GetGuid(), amount = 500m, reason = "Course cancelled" });
        refundResponse.EnsureSuccessStatusCode();
        var refundId = (await refundResponse.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var postRefund = $"/api/v1/fees/refunds/{refundId}/approve";
        var confirmation = new { reason = "rfnd_001" };
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.PostAsJsonAsync(postRefund, confirmation)).StatusCode);
        SetBearer(approver.GetProperty("accessToken").GetString()!);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync(postRefund, confirmation)).StatusCode);
        async Task<HttpResponseMessage> NotifyRefund(string state, long amount, string reference = "rfnd_001")
        {
            var body = JsonSerializer.Serialize(new { @event = "refund." + state, payload = new {
                refund = new { entity = new { id = reference, payment_id = "pay_rzp_m12_001", currency = "INR", amount, status = state } } } });
            using var request = new HttpRequestMessage(HttpMethod.Post, "/api/v1/fees/webhooks/razorpay")
                { Content = new StringContent(body, System.Text.Encoding.UTF8, "application/json") };
            request.Headers.Add("X-Razorpay-Signature", Convert.ToHexStringLower(System.Security.Cryptography.HMACSHA256.HashData(
                System.Text.Encoding.UTF8.GetBytes(razorpayWebhookSecret), System.Text.Encoding.UTF8.GetBytes(body))));
            return await anonClient.SendAsync(request);
        }
        Assert.Equal(HttpStatusCode.BadRequest, (await NotifyRefund("processed", 1500)).StatusCode);
        (await NotifyRefund("processed", 50000)).EnsureSuccessStatusCode();
        (await NotifyRefund("processed", 50000)).EnsureSuccessStatusCode();
        (await _client.PostAsJsonAsync(postRefund, confirmation)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync(postRefund, confirmation)).StatusCode);
        SetBearer(adminToken);

        Assert.False(await VerifyProvider());
        var partialOrders = await _client.GetFromJsonAsync<JsonElement[]>("/api/v1/fees/online-orders");
        var partialOrder = partialOrders!.Single(o => o.GetProperty("providerOrderId").GetString() == order1ProviderId);
        Assert.Equal(1000m, partialOrder.GetProperty("refundableAmount").GetDecimal());
        var paidId = goodWhJson.GetProperty("paymentId").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/fees/refunds",
            new { paymentId = paidId, amount = 1000.01m, reason = "Excess" })).StatusCode);
        var remainder = await _client.PostAsJsonAsync("/api/v1/fees/refunds",
            new { paymentId = paidId, amount = 1000m, reason = "Remaining credit" });
        remainder.EnsureSuccessStatusCode();
        var remainingRefundId = (await remainder.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await NotifyRefund("processed", 50000)).EnsureSuccessStatusCode();
        (await NotifyRefund("processed", 100000, "rfnd_002")).EnsureSuccessStatusCode();
        SetBearer(approver.GetProperty("accessToken").GetString()!);
        (await _client.PostAsJsonAsync($"/api/v1/fees/refunds/{remainingRefundId}/approve", new { reason = "rfnd_002" })).EnsureSuccessStatusCode();
        SetBearer(adminToken);

        // Manual UTR reconciliation on order 2
        (await _client.PutAsJsonAsync("/api/v1/fees/gateway-config", new
        {
            provider = "UpiIntent", upiVpa = "omega.school@okaxis", isEnabled = true, isLiveMode = false
        })).EnsureSuccessStatusCode();
        var order2Resp = await _client.PostAsJsonAsync("/api/v1/fees/online-orders", new { studentId = studentAId, invoiceId = inv2Id, provider = "UpiIntent" });
        Assert.Equal(HttpStatusCode.Created, order2Resp.StatusCode);
        Assert.Contains("data:image/png;base64,", await order2Resp.Content.ReadAsStringAsync());
        var order2Id = (await order2Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var recResp = await _client.PostAsJsonAsync($"/api/v1/fees/online-orders/{order2Id}/reconcile", new { externalReference = "UTR-M12-778899" });
        recResp.EnsureSuccessStatusCode();
        Assert.Equal("reconciled", (await recResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("status").GetString());

        // Double-entry trial balance must remain balanced after gateway settlements
        var tbAfterM12 = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tbAfterM12.GetProperty("isBalanced").GetBoolean());
        Assert.True(tbAfterM12.GetProperty("statements").GetProperty("reconciles").GetBoolean());

        // 11d. Biometric device config, CSV dry-run + commit, signed webhook, and locked session skip
        var stuList = await _client.GetFromJsonAsync<JsonElement>("/api/v1/students?pageSize=20");
        var admA = stuList.GetProperty("items").EnumerateArray().First(s => s.GetProperty("id").GetGuid() == studentAId).GetProperty("admissionNumber").GetString()!;
        var admB = stuList.GetProperty("items").EnumerateArray().First(s => s.GetProperty("id").GetGuid() == studentBId).GetProperty("admissionNumber").GetString()!;

        const string bioSecret = "bio_secret_m12_456";
        var devResp = await _client.PostAsJsonAsync("/api/v1/attendance/biometric/devices", new
        {
            deviceCode = "GATE-01",
            name = "Main Gate eSSL",
            vendor = "eSSL",
            location = "North Gate",
            lateCutoffTime = "08:30",
            defaultSessionSlot = "Morning",
            webhookSecret = bioSecret,
            isActive = true
        });
        devResp.EnsureSuccessStatusCode();
        Assert.DoesNotContain(bioSecret, await _client.GetStringAsync("/api/v1/attendance/biometric/devices"));

        var bioCsv = $"admission_number,date,in_time\n{admA},2026-05-05,08:10\n{admB},2026-05-05,08:50\nUNKNOWN-99,2026-05-05,08:05\n";
        var dryResp = await _client.PostAsync("/api/v1/attendance/biometric/import-csv?lateCutoff=08:30&dryRun=true",
            new StringContent(bioCsv, System.Text.Encoding.UTF8, "text/csv"));
        dryResp.EnsureSuccessStatusCode();
        var dryJson = await dryResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(dryJson.GetProperty("dryRun").GetBoolean());
        Assert.Equal(2, dryJson.GetProperty("matchedStudents").GetInt32());
        Assert.Equal(1, dryJson.GetProperty("unmatchedIdentifiers").GetInt32());

        var commitResp = await _client.PostAsync("/api/v1/attendance/biometric/import-csv?lateCutoff=08:30&dryRun=false",
            new StringContent(bioCsv, System.Text.Encoding.UTF8, "text/csv"));
        commitResp.EnsureSuccessStatusCode();
        var commitJson = await commitResp.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(2, commitJson.GetProperty("matchedStudents").GetInt32());
        Assert.True(commitJson.GetProperty("sessionsUpdated").GetInt32() >= 1);

        var bioWebhookPayload = JsonSerializer.Serialize(new
        {
            punches = new[]
            {
                new { identifier = admA, sessionDate = "2026-05-06", punchTime = "08:20" },
                new { identifier = admB, sessionDate = "2026-05-06", punchTime = "08:55" }
            }
        });
        var bioSig = Convert.ToHexStringLower(System.Security.Cryptography.HMACSHA256.HashData(
            System.Text.Encoding.UTF8.GetBytes(bioSecret),
            System.Text.Encoding.UTF8.GetBytes(bioWebhookPayload)));

        using var badBioReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/attendance/biometric/webhook/GATE-01")
        {
            Content = new StringContent(bioWebhookPayload, System.Text.Encoding.UTF8, "application/json")
        };
        badBioReq.Headers.Add("X-Biometric-Signature", "invalid-sig");
        Assert.Equal(HttpStatusCode.Unauthorized, (await anonClient.SendAsync(badBioReq)).StatusCode);

        using var goodBioReq = new HttpRequestMessage(HttpMethod.Post, "/api/v1/attendance/biometric/webhook/GATE-01")
        {
            Content = new StringContent(bioWebhookPayload, System.Text.Encoding.UTF8, "application/json")
        };
        goodBioReq.Headers.Add("X-Biometric-Signature", bioSig);
        var goodBioResp = await anonClient.SendAsync(goodBioReq);
        goodBioResp.EnsureSuccessStatusCode();
        Assert.Equal(2, (await goodBioResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("matchedStudents").GetInt32());

        var bioLogs = await _client.GetFromJsonAsync<JsonElement>("/api/v1/attendance/biometric/logs");
        Assert.True(bioLogs.GetArrayLength() >= 2);

        // 11e. CBSE 8-Point & NEP-2020 Holistic Progress Card PDF generation
        var studentAResults = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/students/{studentAId}/results");
        var transcript = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/students/{studentAId}/transcript");
        Assert.Equal(studentAResults.GetArrayLength(), transcript.GetArrayLength());
        if (studentAResults.GetArrayLength() > 0)
        {
            var revId = studentAResults[0].GetProperty("id").GetGuid();
            var cbsePdf = await _client.GetByteArrayAsync($"/api/v1/results/{revId}/report-card/pdf?format=cbse");
            Assert.Equal("%PDF-"u8.ToArray(), cbsePdf[..5]);
            var nepPdf = await _client.GetByteArrayAsync($"/api/v1/results/{revId}/report-card/pdf?format=nep2020");
            Assert.Equal("%PDF-"u8.ToArray(), nepPdf[..5]);
        }

        var nextYear = await _client.PostAsJsonAsync("/api/v1/academic-years", new
        {
            code = "2027-28", name = "Next year", startDate = "2027-04-01", endDate = "2028-03-31"
        });
        nextYear.EnsureSuccessStatusCode();
        var nextId = (await nextYear.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var nextSection = await _client.PostAsJsonAsync("/api/v1/sections", new
        {
            academicYearId = nextId, gradeLevelId = gradeId, name = "Promotion", capacity = 2
        });
        nextSection.EnsureSuccessStatusCode();
        var nextSectionId = (await nextSection.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Task<HttpResponseMessage> Promote(params Guid[] ids) => _client.PostAsJsonAsync("/api/v1/enrolments/promote", new
        {
            fromAcademicYearId = yearId, toAcademicYearId = nextId, toGradeLevelId = gradeId,
            toSectionId = nextSectionId, studentIds = ids
        });
        Assert.Equal(HttpStatusCode.Conflict, (await Promote(studentAId, Guid.NewGuid())).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await Promote(studentAId, studentBId, Guid.NewGuid())).StatusCode);
        var promoted = await Promote(studentAId, studentAId);
        promoted.EnsureSuccessStatusCode();
        Assert.Equal(1, (await promoted.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("promotedCount").GetInt32());
        Assert.Equal(HttpStatusCode.Conflict, (await Promote(studentAId)).StatusCode);

        SetBearer(g1Tok);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/office/cases")).StatusCode);
        SetBearer(teacherToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/office/visits")).StatusCode);
        SetBearer(adminToken);
        async Task<Guid> Register(string route, object data)
        {
            var response = await _client.PostAsJsonAsync("/api/v1/office/" + route, data);
            response.EnsureSuccessStatusCode();
            return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        }
        var campusId = await Register("campuses", new { name = "North", address = "Test lane" });
        var visitId = await Register("visits", new { campusId, visitor = "Example", host = "Principal", purpose = "Meeting" });
        var visitUrl = $"/api/v1/office/visits/{visitId}/checkout";
        (await _client.PostAsync(visitUrl, null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync(visitUrl, null)).StatusCode);
        var caseId = await Register("cases", new { studentId = studentAId, category = "Health", notes = "Synthetic test" });
        await Register($"cases/{caseId}/resolve", new { resolution = "Closed" });
        var assetId = await Register("assets", new { campusId, name = "Printer", assetTag = "IT-1", location = "Office", custodianId = teacherEmpId });
        (await _client.PostAsync($"/api/v1/office/assets/{assetId}/retire", null)).EnsureSuccessStatusCode();
        var day = DateOnly.FromDateTime(DateTime.UtcNow);
        var presenceId = await Register("presence", new { employeeId = teacherEmpId, day, status = "Late" });
        Assert.Equal(presenceId, await Register("presence", new { employeeId = teacherEmpId, day, status = "Present" }));
        var summary = await _client.GetFromJsonAsync<JsonElement>("/api/v1/office/overview");
        Assert.Equal(1, summary.GetProperty("staffPresent").GetInt32());
        Assert.Equal(0, summary.GetProperty("visitors").GetInt32());
        Assert.Equal(0, summary.GetProperty("openCases").GetInt32());
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsync($"/api/v1/office/students/{studentAId}/graduate", null)).StatusCode);
        var ride = rides.EnumerateArray().First(r => r.GetProperty("studentId").GetGuid() == studentAId).GetProperty("id").GetGuid();
        (await _client.PostAsync($"/api/v1/transport/assignments/{ride}/end", null)).EnsureSuccessStatusCode();
        (await _client.PostAsync($"/api/v1/office/students/{studentAId}/graduate", null)).EnsureSuccessStatusCode();
        var alumni = await _client.GetFromJsonAsync<JsonElement>("/api/v1/office/alumni");
        Assert.Contains(alumni.EnumerateArray(), a => a.GetProperty("id").GetGuid() == studentAId);
    }

    private sealed class IntegrationFixture : HttpMessageHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            var data = await request.Content!.ReadAsStringAsync(ct);
            Assert.DoesNotContain("Section A Meeting", data);
            Assert.DoesNotContain("Only for A", data);
            if (request.RequestUri!.IsLoopback)
            {
                Assert.Contains("ungradedHomework", data);
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(new { response = "Fixture priorities" }) };
            }
            Assert.True(request.Headers.Contains("Idempotency-Key"));
            Assert.Contains("SMS", data);
            return new HttpResponseMessage(HttpStatusCode.Accepted);
        }
    }

    private sealed class ProviderFixture : HttpMessageHandler
    {
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            if (request.Method == HttpMethod.Get)
            {
                Assert.Equal("https://api.razorpay.com/v1/payments/pay_rzp_m12_001", request.RequestUri!.AbsoluteUri);
                Assert.Equal("Basic", request.Headers.Authorization!.Scheme);
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = JsonContent.Create(new {
                    id = "pay_rzp_m12_001", order_id = "order_testverified", currency = "INR",
                    amount = 150000, amount_refunded = 0, status = "captured", captured = true }) };
            }
            Assert.Equal("https://api.razorpay.com/v1/orders", request.RequestUri!.AbsoluteUri);
            Assert.Equal("Basic", request.Headers.Authorization!.Scheme);
            var data = await request.Content!.ReadFromJsonAsync<JsonElement>(ct);
            Assert.Equal(150000, data.GetProperty("amount").GetInt64());
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = JsonContent.Create(new { id = "order_testverified", status = "created", amount = 150000,
                    currency = "INR", receipt = data.GetProperty("receipt").GetString() })
            };
        }
    }
}

